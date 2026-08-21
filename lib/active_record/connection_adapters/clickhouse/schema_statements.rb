# frozen_string_literal: true

require 'clickhouse-activerecord/version'

module ActiveRecord
  module ConnectionAdapters
    module Clickhouse
      module SchemaStatements
        DEFAULT_RESPONSE_FORMAT = 'JSONCompactEachRowWithNamesAndTypes'.freeze

        READ_QUERY = ActiveRecord::ConnectionAdapters::AbstractAdapter.build_read_query_regexp(
          :close, :declare, :fetch, :move, :set, :show
        ) # :nodoc:
        private_constant :READ_QUERY

        def initialize(...)
          super

          @notice_receiver_sql_warnings = []
        end

        def raw_execute(sql, name, async: false, allow_retry: false, materialize_transactions: true)
          log(sql, name, async: async) do
            with_raw_connection(allow_retry: allow_retry, materialize_transactions: materialize_transactions) do |conn|
              result = do_execute(sql, name, settings: {})
              verified!
              handle_warnings(result)
              result
            end
          end
        end

        def execute(sql, name = nil, settings: {})
          do_execute(sql, name, settings: settings)
        end

        def execute_batch(statements, name = nil, **kwargs)
          statements.each do |statement|
            execute(statement, name, **kwargs)
          end
        end

        # Execute a SQL query and stream the response body to a temporary file.
        # Returns the path to the temp file.
        # @param [String] sql
        # @param [String] name
        # @param [String] format
        # @param [Hash] settings
        # @return [String] path to the temp file
        def execute_to_file(sql, name = nil, format: DEFAULT_RESPONSE_FORMAT, settings: {})
          formatted_sql = apply_format(sql, format)
          request_params = @connection_config || {}

          log(formatted_sql, [adapter_name, 'Stream', name].compact.join(' ')) do
            @lock.synchronize do
              req = Net::HTTP::Post.new("/?#{request_params.merge(settings).to_param}", {
                'Content-Type' => 'application/x-www-form-urlencoded',
                'User-Agent' => "Clickhouse ActiveRecord #{ClickhouseActiverecord::VERSION}",
              })

              file = Tempfile.new('clickhouse-activerecord', binmode: true)
              @connection.request(req, formatted_sql) do |response|
                if response.code.to_i == 200
                  response.read_body do |chunk|
                    file.write(chunk)
                  end
                  file.close
                  return file.path
                else
                  body = response.body
                  case body
                  when /DB::Exception:.*\(UNKNOWN_DATABASE\)/
                    raise ActiveRecord::NoDatabaseError
                  when /DB::Exception:.*\(DATABASE_ALREADY_EXISTS\)/
                    raise ActiveRecord::DatabaseAlreadyExists
                  else
                    raise ActiveRecord::ActiveRecordError, "Response code: #{response.code}:\n#{body}"
                  end
                end
              end
            end
          end
        end

        # Returns nil rather than true: since Rails 8.0 the returned value is fed
        # through type_for_attribute(...).deserialize, which crashes on a bare true.
        def exec_insert(sql, name, _binds, _pk = nil, _sequence_name = nil, returning: nil)
          new_sql = sql.dup.sub(/ (DEFAULT )?VALUES/, " VALUES")
          do_execute(new_sql, name, format: nil)
          nil
        end

        def internal_exec_query(sql, name = nil, binds = [], prepare: false, async: false, allow_retry: false)
          result = do_execute(sql, name)
          columns = result['meta'].map { |m| m['name'] }
          types = {}
          result['meta'].each_with_index do |m, i|
            # need use column name and index after commit in 7.2:
            # https://github.com/rails/rails/commit/24dbf7637b1d5cd6eb3d7100b8d0f6872c3fee3c
            types[m['name']] = types[i] = type_map.lookup(m['type'])
          end
          ActiveRecord::Result.new(columns, result['data'], types)
        rescue ActiveRecord::ActiveRecordError => e
          raise e
        rescue Net::ReadTimeout, Net::WriteTimeout, Net::OpenTimeout => e
          raise ActiveRecord::ConnectionFailed, "Response: #{e.message}"
        rescue StandardError => e
          raise ActiveRecord::ActiveRecordError, "Response: #{e.message}"
        end

        def exec_insert_all(sql, name)
          do_execute(sql, name, format: nil)
          true
        end

        # @link https://clickhouse.com/docs/en/sql-reference/statements/alter/update
        def exec_update(_sql, _name = nil, _binds = [])
          do_execute(_sql, _name, format: nil)
          0
        end

        # @link https://clickhouse.com/docs/en/sql-reference/statements/delete
        def exec_delete(_sql, _name = nil, _binds = [])
          log(_sql, "#{adapter_name} #{_name}") do
            res = request(_sql)
            begin
              data = JSON.parse(res.header['x-clickhouse-summary'])
              data['result_rows'].to_i
            rescue JSONError
              0
            end
          end
        end

        def write_query?(sql) # :nodoc:
          !READ_QUERY.match?(sql)
        rescue ArgumentError # Invalid encoding
          !READ_QUERY.match?(sql.b)
        end

        def tables(name = nil)
          result = do_system_execute("SHOW TABLES WHERE name NOT LIKE '.inner_id.%'", name)
          return [] if result.nil?
          result['data'].flatten
        end

        def views(name = nil)
          result = do_system_execute("SHOW TABLES WHERE engine = 'View'", name)
          return [] if result.nil?
          result['data'].flatten
        end

        def functions
          result = do_system_execute("SELECT name FROM system.functions WHERE origin = 'SQLUserDefined'")
          return [] if result.nil?
          result['data'].flatten
        end

        def dictionaries(name = nil)
          result = do_system_execute("SELECT name FROM system.dictionaries WHERE database = #{quote(current_database)}", name)
          return [] if result.nil?
          result['data'].flatten
        end

        def show_create_dictionary(dictionary)
          result = do_system_execute("SHOW CREATE DICTIONARY #{quote_table_name(dictionary)}")
          return if result.nil?

          result['data'].try(:first).try(:first)&.gsub(/[\n\s]+/m, ' ')
        end

        def show_create_function(function)
          do_execute("SELECT create_query FROM system.functions WHERE origin = 'SQLUserDefined' AND name = '#{function}'", format: nil).sub(/\ACREATE FUNCTION/, 'CREATE OR REPLACE FUNCTION')
        end

        def table_options(table)
          sql = show_create_table(table)
          { options: sql.gsub(/^(?:.*?)(?:ENGINE = (.*?))?( AS SELECT .*?)?$/, '\\1').presence, as: sql.match(/^CREATE (?:.*?) AS (SELECT .*?)$/).try(:[], 1) }.compact
        end

        # Not indexes on clickhouse
        def indexes(table_name, name = nil)
          []
        end

        def add_index_options(table_name, expression, **options)
          options.assert_valid_keys(:name, :type, :granularity, :first, :after, :if_not_exists, :if_exists)

          validate_index_length!(table_name, options[:name])

          IndexDefinition.new(table_name, options[:name], expression, options[:type], options[:granularity], first: options[:first], after: options[:after], if_not_exists: options[:if_not_exists], if_exists: options[:if_exists])
        end

        def data_sources
          tables
        end

        def do_system_execute(sql, name = nil)
          log_with_debug(sql, "#{adapter_name} #{name}") do
            res = request(sql, DEFAULT_RESPONSE_FORMAT)
            process_response(res, DEFAULT_RESPONSE_FORMAT, sql)
          end
        end

        def do_execute(sql, name = nil, format: DEFAULT_RESPONSE_FORMAT, settings: {})
          log(sql, "#{adapter_name} #{name}") do
            res = request(sql, format, settings)
            process_response(res, format, sql)
          end
        end

        if ::ActiveRecord::version >= Gem::Version.new('7.2')
          def schema_migration
            pool.schema_migration
          end

          def migration_context
            pool.migration_context
          end

          def internal_metadata
            pool.internal_metadata
          end
        end

        def assume_migrated_upto_version(version, migrations_paths = nil)
          version = version.to_i
          sm_table = quote_table_name(schema_migration.table_name)

          migrated = migration_context.get_all_versions
          versions = migration_context.migrations.map(&:version)

          unless migrated.include?(version)
            exec_insert "INSERT INTO #{sm_table} (version) VALUES (#{quote(version.to_s)})", nil, nil
          end

          inserting = (versions - migrated).select { |v| v < version }
          if inserting.any?
            if (duplicate = inserting.detect { |v| inserting.count(v) > 1 })
              raise "Duplicate migration #{duplicate}. Please renumber your migrations to resolve the conflict."
            end
            do_execute(insert_versions_sql(inserting), nil, format: nil, settings: {max_partitions_per_insert_block: [100, inserting.size].max})
          end
        end

        # Fix insert_all method
        # https://github.com/PNixx/clickhouse-activerecord/issues/71#issuecomment-1923244983
        def with_yaml_fallback(value) # :nodoc:
          if value.is_a?(Array) || value.is_a?(Hash)
            value
          else
            super
          end
        end

        # Returns a hash of table names to their engine types
        def table_engines(table_names = nil)
          table_names_sql = if table_names.present?
            "AND name IN (#{table_names.map { |name| "'#{name}'" }.join(', ')})"
          end

          sql = <<~SQL
            SELECT name, engine FROM system.tables
            WHERE database = currentDatabase()
            #{table_names_sql}
          SQL

          result = do_system_execute(sql)
          return {} if result.nil?

          result['data'].to_h { |row| [row[0], row[1]] }
        end

        # @see https://clickhouse.com/docs/sql-reference/statements/truncate
        # Additionally add 'Dictionary' because it is returned from 'show tables'.
        TRUNCATE_UNSUPPORTED_ENGINES = %w[View File URL Buffer Null Dictionary].freeze

        def build_truncate_statements(table_names)
          engines = table_engines(table_names)
          tables_to_truncate = table_names.select do |table_name|
            engine = engines[table_name]
            engine.nil? || !TRUNCATE_UNSUPPORTED_ENGINES.include?(engine)
          end

          super(tables_to_truncate)
        end

        def create_savepoint(name = current_savepoint_name)
          # internal_execute("SELECT 1 /* CREATE SAVEPOINT '#{name}' is not supported */", "TRANSACTION")
        end

        def exec_rollback_to_savepoint(name = current_savepoint_name)
          # internal_execute("SELECT 1 /* ROLLBACK TO SAVEPOINT '#{name}' is not supported */", "TRANSACTION")
        end

        def release_savepoint(name = current_savepoint_name)
          # internal_execute("SELECT 1 /* RELEASE SAVEPOINT '#{name}' is not supported */", "TRANSACTION")
        end

        private

        # Make HTTP request to ClickHouse server
        # @param [String] sql
        # @param [String, nil] format
        # @param [Hash] settings
        # @return [Net::HTTPResponse]
        def request(sql, format = nil, settings = {})
          sql = sql.chomp(';')
          formatted_sql = apply_format(sql, format)
          request_params = @connection_config || {}
          @lock.synchronize do
            @connection.post("/?#{request_params.merge(settings).to_param}", formatted_sql, {
              'User-Agent' => "Clickhouse ActiveRecord #{ClickhouseActiverecord::VERSION}",
              'Content-Type' => 'application/x-www-form-urlencoded',
            })
          end
        end

        def apply_format(sql, format)
          format ? "#{sql} FORMAT #{format}" : sql
        end

        def process_response(res, format, sql = nil)
          case res.code.to_i
          when 200
            if res.body.to_s.include?("DB::Exception")
              raise ActiveRecord::ActiveRecordError, "Response code: #{res.code}:\n#{res.body}#{sql ? "\nQuery: #{sql}" : ''}"
            else
              format_body_response(res.body, format)
            end
          else
            case res.body
              when /DB::Exception:.*\(UNKNOWN_DATABASE\)/
                raise ActiveRecord::NoDatabaseError
              when /DB::Exception:.*\(DATABASE_ALREADY_EXISTS\)/
                raise ActiveRecord::DatabaseAlreadyExists
              else
                raise ActiveRecord::ActiveRecordError, "Response code: #{res.code}:\n#{res.body}"
            end
          end
        rescue JSON::ParserError
          res.body
        end

        def log_with_debug(sql, name = nil)
          return yield unless @debug
          log(sql, "#{name} (system)") { yield }
        end

        def schema_creation
          Clickhouse::SchemaCreation.new(self)
        end

        def create_table_definition(table_name, **options)
          Clickhouse::TableDefinition.new(self, table_name, **options)
        end

        def new_column_from_field(table_name, field, _definitions)
          column_name, sql_type, default_type, default_expression = field
          type_metadata = fetch_type_metadata(sql_type)
          default_value = extract_value_from_default(default_expression, default_type)
          default_function = extract_default_function(default_expression)
          cast_type = lookup_cast_type(sql_type)
          default_value = cast_type.cast(default_value)

          args = [column_name]
          args << cast_type if ::ActiveRecord::version >= Gem::Version.new('8.1')
          args += [default_value, type_metadata, field[1].include?('Nullable'), default_function]

          Clickhouse::Column.new(*args, codec: field[5].presence)
        end

        def handle_warnings(sql)
          @notice_receiver_sql_warnings.each do |warning|
            next if warning_ignored?(warning)

            warning.sql = sql
            ActiveRecord.db_warnings_action.call(warning)
          end
        end

        protected

        def table_structure(table_name)
          result = do_system_execute("DESCRIBE TABLE #{quote_table_name(table_name)}", table_name)
          data = result['data']

          return data unless data.empty?

          raise ActiveRecord::StatementInvalid, "Could not find table '#{table_name}'"
        end
        alias column_definitions table_structure

        private

        # Extracts the value from a PostgreSQL column default definition.
        def extract_value_from_default(default_expression, default_type)
          return nil if default_type != 'DEFAULT' || default_expression.blank?
          return nil if has_default_function?(default_expression)

          # Convert string
          return $1 if default_expression.match(/^'(.*?)'$/)

          default_expression
        end

        def extract_default_function(default) # :nodoc:
          default if has_default_function?(default)
        end

        def has_default_function?(default) # :nodoc:
          (%r{\w+\(.*\)} === default)
        end

        def format_body_response(body, format)
          return body if body.blank?

          case format
          when 'JSONCompact'
            format_from_json_compact(body)
          when 'JSONCompactEachRowWithNamesAndTypes'
            format_from_json_compact_each_row_with_names_and_types(body)
          else
            body
          end
        end

        def format_from_json_compact(body)
          parse_json_payload(body)
        end

        def format_from_json_compact_each_row_with_names_and_types(body)
          rows = body.split("\n").map { |row| parse_json_payload(row) }
          names, types, *data = rows

          meta = names.zip(types).map do |name, type|
            {
              'name' => name,
              'type' => type
            }
          end

          {
            'meta' => meta,
            'data' => data
          }
        end

        def parse_json_payload(payload)
          JSON.parse(payload, decimal_class: BigDecimal)
        end
      end
    end
  end
end
