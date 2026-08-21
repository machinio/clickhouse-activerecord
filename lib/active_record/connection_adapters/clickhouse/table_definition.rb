# frozen_string_literal: true

module ActiveRecord
  module ConnectionAdapters
    module Clickhouse
      class TableDefinition < ActiveRecord::ConnectionAdapters::TableDefinition

        attr_reader :view, :materialized, :if_not_exists, :to, :comment

        def initialize(
            conn,
            name,
            temporary: false,
            if_not_exists: false,
            options: nil,
            as: nil,
            comment: nil,
            view: false,
            materialized: false,
            to: nil,
            **
          )
          @conn = conn
          @columns_hash = {}
          @indexes = []
          @foreign_keys = []
          @primary_keys = nil
          @temporary = temporary
          @if_not_exists = if_not_exists
          @options = options
          @as = as
          @name = name
          @comment = comment
          @view = view || materialized
          @materialized = materialized
          @to = to
        end

        def integer(*args, **options)
          # default to unsigned
          unsigned = options[:unsigned]
          unsigned = true if unsigned.nil?

          kind = unsigned ? :uint32 : :int32 # default

          if options[:limit]
            if unsigned
              kind = :uint8       if options[:limit] == 1
              kind = :uint16      if options[:limit] == 2
              kind = :uint32      if [3,4].include?(options[:limit])
              kind = :uint64      if [5,6,7].include?(options[:limit])
              kind = :big_integer if options[:limit] == 8
              kind = :uint256     if options[:limit] > 8
            else
              kind = :int8       if options[:limit] == 1
              kind = :int16      if options[:limit] == 2
              kind = :int32      if [3,4].include?(options[:limit])
              kind = :int64     if options[:limit] > 5 && options[:limit] <= 8
              kind = :int128     if options[:limit] > 8 && options[:limit] <= 16
              kind = :int256     if options[:limit] > 16
            end
          end
          args.each { |name| column(name, kind, **options.except(:limit, :unsigned)) }
        end

        def datetime(*args, **options)
          kind = :datetime

          if options[:precision]
            kind = :datetime64
          end

          args.each { |name| column(name, kind, **options) }
        end

        def uuid(*args, **options)
          args.each { |name| column(name, :uuid, **options) }
        end

        def enum(*args, **options)
          kind = :enum8

          unless options[:value].is_a? Hash
            raise ArgumentError, "Column #{args.first}: option 'value' must be Hash, got: #{options[:value].class}"
          end

          if options[:limit]
            kind = :enum8  if options[:limit] == 1
            kind = :enum16 if options[:limit] == 2
          end

          sql_value = options[:value].each_with_object([]) { |(k, v), arr| arr.push("'#{k}' = #{v}") }.join(', ')
          sql_kind = "#{kind.to_s.capitalize}(#{sql_value})"

          args.each { |name| column(name, sql_kind, **options.except(:limit, :value)) }
        end

        def map(*args, **options)
          key_type = options[:key_type].to_s.camelize
          value_type = options[:value_type].to_s.camelize

          args.each { |name| column(name, :"Map(#{key_type}, #{value_type})", **options.except(:limit, :key_type, :value_type)) }
        end

        def point(*args, **options)
          kind = :point

          args.each { |name| column(name, kind, **options) }
        end

        private

        def valid_column_definition_options
          super + [:array, :low_cardinality, :fixed_string, :value, :type, :map, :codec, :materialized]
        end
      end

      # Describes a ClickHouse dictionary.
      # @link https://clickhouse.com/docs/en/sql-reference/statements/create/dictionary
      class DictionaryDefinition
        attr_reader :name, :columns, :primary_key, :source, :layout, :lifetime,
                    :settings, :comment, :if_not_exists, :force, :database

        def initialize(
          name,
          primary_key:,
          layout:,
          source: nil,
          source_table: nil,
          lifetime: nil,
          settings: nil,
          comment: nil,
          if_not_exists: false,
          force: false,
          database: nil
        )
          if source.nil? && source_table.nil?
            raise ArgumentError, 'either :source or :source_table must be given'
          end

          @name = name
          @columns = []
          @primary_key = Array(primary_key)
          @source = source
          @source_table = source_table
          @layout = layout
          @lifetime = lifetime
          @settings = settings
          @comment = comment
          @if_not_exists = if_not_exists
          @force = force
          @database = database
        end

        # Mirrors TableDefinition#column so migrations read the same way.
        def column(name, type, default: nil, expression: nil, hierarchical: false, injective: false)
          @columns << {
            name: name,
            type: type,
            default: default,
            expression: expression,
            hierarchical: hierarchical,
            injective: injective
          }

          self
        end

        # Resolves :source_table into a CLICKHOUSE source pointing at the current
        # database, so migrations never have to know the database name themselves.
        def source_clause(current_database)
          return source if source

          db = database || current_database

          "CLICKHOUSE(TABLE '#{@source_table}'#{" DB '#{db}'" if db.present?})"
        end
      end

      class IndexDefinition
        attr_reader :table, :name, :expression, :type, :granularity, :first, :after, :if_exists, :if_not_exists

        def initialize(table, name, expression, type, granularity, first:, after:, if_exists:, if_not_exists:)
          @table = table
          @name = name
          @expression = expression
          @type = type
          @granularity = granularity
          @first = first
          @after = after
          @if_exists = if_exists
          @if_not_exists = if_not_exists
        end

      end
    end
  end
end
