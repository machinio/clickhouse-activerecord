# frozen_string_literal: true

RSpec.describe 'Migration', :migrations do
  describe 'performs migrations' do
    let(:model) do
      Class.new(ActiveRecord::Base) do
        self.table_name = 'some'
      end
    end
    let(:directory) { raise 'NotImplemented' }
    let(:migrations_dir) { File.join(FIXTURES_PATH, 'migrations', directory) }
    let(:migration_context) { ActiveRecord::MigrationContext.new(migrations_dir, model.connection.schema_migration, model.connection.internal_metadata) }

    connection_config = ActiveRecord::Base.connection_db_config.configuration_hash

    subject do
      quietly { migration_context.up }
    end

    context 'database creation' do
      let(:db) { (0...8).map { (65 + rand(26)).chr }.join.downcase }

      it 'create' do
        model.connection.create_database(db)
      end

      after { model.connection.drop_database(db) }
    end

    context 'table creation' do
      context 'plain' do
        let(:directory) { 'plain_table_creation' }

        it 'creates a table' do
          subject

          current_schema = schema(model)

          expect(current_schema.keys.count).to eq(2)
          expect(current_schema).to have_key('id')
          expect(current_schema).to have_key('date')
          expect(current_schema['id'].sql_type).to eq('UInt64')
          expect(current_schema['date'].sql_type).to eq('Date')
        end
      end

      context 'dsl' do
        context 'empty' do
          let(:directory) { 'dsl_table_creation' }
          it 'creates a table' do
            subject

            current_schema = schema(model)

            expect(current_schema.keys.count).to eq(1)
            expect(current_schema).to have_key('id')
            expect(current_schema['id'].sql_type).to eq('UInt32')
          end
        end

        context 'without id' do
          let(:directory) { 'dsl_create_view_without_id' }
          it 'creates a table' do
            subject

            current_schema = schema(model)

            expect(current_schema.keys.count).to eq(1)
            expect(current_schema).to_not have_key('id')
            expect(current_schema['col'].sql_type).to eq('String')
          end
        end

        context 'with buffer table' do
          let(:directory) { 'dsl_table_buffer_creation' }
          it 'creates a table' do
            subject

            expect(ActiveRecord::Base.connection.tables).to include('some_buffers')
          end
        end

        context 'with engine' do
          let(:directory) { 'dsl_table_with_engine_creation' }
          it 'creates a table' do
            subject

            current_schema = schema(model)

            expect(current_schema.keys.count).to eq(2)
            expect(current_schema).to have_key('id')
            expect(current_schema).to have_key('date')
            expect(current_schema['id'].sql_type).to eq('UInt32')
            expect(current_schema['date'].sql_type).to eq('Date')
          end
        end

        context 'types' do
          context 'decimal' do
            let(:directory) { 'dsl_table_with_decimal_creation' }
            it 'creates a table with valid scale and precision' do
              subject

              current_schema = schema(model)

              expect(current_schema.keys.count).to eq(4)
              expect(current_schema).to have_key('id')
              expect(current_schema).to have_key('money')
              expect(current_schema).to have_key('balance')
              expect(current_schema['id'].sql_type).to eq('UInt32')
              expect(current_schema['money'].sql_type).to eq('Nullable(Decimal(16, 4))')
              expect(current_schema['balance'].sql_type).to eq('Decimal(32, 2)')
              expect(current_schema['balance'].default).to eq(0.0)
              expect(current_schema['paid'].default).to eq(1.15)
            end
          end

          context 'uuid' do
            let(:directory) { 'dsl_table_with_uuid_creation' }
            it 'creates a table with uuid columns' do
              subject

              current_schema = schema(model)

              expect(current_schema.keys.count).to eq(2)
              expect(current_schema).to have_key('col1')
              expect(current_schema).to have_key('col2')
              expect(current_schema['col1'].sql_type).to eq('UUID')
              expect(current_schema['col2'].sql_type).to eq('Nullable(UUID)')
            end
          end

          context 'datetime' do
            let(:directory) { 'dsl_table_with_datetime_creation' }
            it 'creates a table with datetime columns' do
              subject

              current_schema = schema(model)

              expect(current_schema.keys.count).to eq(2)
              expect(current_schema).to have_key('datetime')
              expect(current_schema).to have_key('datetime64')
              expect(current_schema['datetime'].sql_type).to eq('DateTime')
              expect(current_schema['datetime'].default).to be_nil
              expect(current_schema['datetime'].default_function).to eq('now()')
              expect(current_schema['datetime64'].sql_type).to eq('Nullable(DateTime64(3))')
              expect(current_schema['datetime64'].default).to be_nil
              expect(current_schema['datetime64'].default_function).to eq('now64()')
            end
          end

          context 'low_cardinality' do
            let(:directory) { 'dsl_table_with_low_cardinality_creation' }
            it 'creates a table with low cardinality columns' do
              subject

              current_schema = schema(model)

              expect(current_schema.keys.count).to eq(5)
              expect(current_schema).to have_key('col1')
              expect(current_schema).to have_key('col2')
              expect(current_schema).to have_key('col3')
              expect(current_schema).to have_key('col4')
              expect(current_schema).to have_key('col5')
              expect(current_schema['col1'].sql_type).to eq('LowCardinality(String)')
              expect(current_schema['col1'].default).to eq('col')
              expect(current_schema['col2'].sql_type).to eq('LowCardinality(Nullable(String))')
              expect(current_schema['col3'].sql_type).to eq('Array(LowCardinality(Nullable(String)))')
              expect(current_schema['col4'].sql_type).to eq('Map(String, LowCardinality(Nullable(String)))')
              expect(current_schema['col5'].sql_type).to eq('Map(String, Array(LowCardinality(Nullable(String))))')
            end
          end

          context 'fixed_string' do
            let(:directory) { 'dsl_table_with_fixed_string_creation' }
            it 'creates a table with fixed string columns' do
              subject

              current_schema = schema(model)

              expect(current_schema.keys.count).to eq(4)
              expect(current_schema).to have_key('fixed_string1')
              expect(current_schema).to have_key('fixed_string16_array')
              expect(current_schema).to have_key('fixed_string16_map')
              expect(current_schema).to have_key('fixed_string16_map_array')
              expect(current_schema['fixed_string1'].sql_type).to eq('FixedString(1)')
              expect(current_schema['fixed_string16_array'].sql_type).to eq('Array(Nullable(FixedString(16)))')
              expect(current_schema['fixed_string16_map'].sql_type).to eq('Map(String, Nullable(FixedString(16)))')
              expect(current_schema['fixed_string16_map_array'].sql_type).to eq('Map(String, Array(Nullable(FixedString(16))))')
            end
          end

          context 'enum' do
            let(:directory) { 'dsl_table_with_enum_creation' }
            it 'creates a table with enum columns' do
              subject

              current_schema = schema(model)

              expect(current_schema.keys.count).to eq(3)
              expect(current_schema).to have_key('enum8')
              expect(current_schema).to have_key('enum16')
              expect(current_schema).to have_key('enum_nullable')
              expect(current_schema['enum8'].sql_type).to eq("Enum8('key1' = 1, 'key2' = 2)")
              expect(current_schema['enum8'].default).to eq('key1')
              expect(current_schema['enum16'].sql_type).to eq("Enum16('key1' = 1, 'key2' = 2)")
              expect(current_schema['enum_nullable'].sql_type).to eq("Nullable(Enum8('key1' = 1, 'key2' = 2))")
            end
          end

          context 'point' do
            let(:directory) { 'dsl_table_with_point_creation' }
            it 'creates a table with point columns' do
              subject

              current_schema = schema(model)

              expect(current_schema.keys.count).to eq(1)
              expect(current_schema).to have_key('point')
              expect(current_schema['point'].sql_type).to eq("Point")
            end
          end
        end

        context 'no database' do
          before(:all) do
            ActiveRecord::Base.establish_connection(connection_config.merge(database: 'test_not_exist'))
          end

          after(:all) do
            ActiveRecord::Base.establish_connection(connection_config)
          end

          let(:directory) { 'plain_table_creation' }
          it 'raise error' do
            expect { subject }.to raise_error(ActiveRecord::NoDatabaseError)
          end
        end

        context 'creates a view' do
          let(:directory) { 'dsl_create_view_with_to_section' }
          it 'creates a view' do
            subject

            expect(ActiveRecord::Base.connection.tables).to include('some_view')
          end
        end

        context 'drops a view' do
          let(:directory) { 'dsl_create_view_without_to_section' }
          it 'drops a view' do
            subject

            expect(ActiveRecord::Base.connection.tables).to include('some_view')

            quietly do
              migration_context.down
            end

            expect(ActiveRecord::Base.connection.tables).not_to include('some_view')
          end
        end

        context 'integer' do
          let(:directory) { 'dsl_table_with_integer_creation' }

          it 'honors unsigned: false even when limit is omitted' do
            subject

            current_schema = schema(model)

            expect(current_schema['default_int'].sql_type).to eq('Nullable(UInt32)')
            expect(current_schema['signed_no_limit'].sql_type).to eq('Int32')
            expect(current_schema['signed_no_limit'].default).to eq(-1)
            expect(current_schema['signed_small'].sql_type).to eq('Int8')
            expect(current_schema['signed_int32'].sql_type).to eq('Int32')
            expect(current_schema['signed_int64'].sql_type).to eq('Int64')
            expect(current_schema['unsigned_tiny'].sql_type).to eq('UInt8')
          end
        end

        context 'with index' do
          let(:directory) { 'dsl_create_table_with_index' }

          it 'creates a table' do
            quietly { migration_context.up(1) }

            expect(ActiveRecord::Base.connection.show_create_table('some')).to include('INDEX idx (int1 * int2, date) TYPE minmax GRANULARITY 3')

            quietly { migration_context.up(2) }

            expect(ActiveRecord::Base.connection.show_create_table('some')).to_not include('INDEX idx')

            quietly { migration_context.up(3) }

            expect(ActiveRecord::Base.connection.show_create_table('some')).to include('INDEX idx2 int1 * int2 TYPE set(10) GRANULARITY 4')
          end

          it 'add index if not exists' do
            subject

            expect { ActiveRecord::Base.connection.add_index('some', 'int1 + int2', name: 'idx2', type: 'minmax', granularity: 1) }.to raise_error(ActiveRecord::ActiveRecordError, include('already exists'))

            ActiveRecord::Base.connection.add_index('some', 'int1 + int2', name: 'idx2', type: 'minmax', granularity: 1, if_not_exists: true)
          end

          it 'drop index if exists' do
            subject

            expect { ActiveRecord::Base.connection.remove_index('some', 'idx3') }.to raise_error(ActiveRecord::ActiveRecordError, include('Cannot find index'))

            ActiveRecord::Base.connection.remove_index('some', 'idx2')
          end

          it 'rebuid index' do
            subject

            expect { ActiveRecord::Base.connection.rebuild_index('some', 'idx3') }.to raise_error(ActiveRecord::ActiveRecordError, include('Unknown index'))

            # expect { ActiveRecord::Base.connection.rebuild_index('some', 'idx3', if_exists: true) }.to_not raise_error

            ActiveRecord::Base.connection.rebuild_index('some', 'idx2')
          end

          it 'clear index' do
            subject

            ActiveRecord::Base.connection.clear_index('some', 'idx2')
          end
        end
      end
    end

    describe 'drop table' do
      let(:directory) { 'dsl_drop_table' }
      it 'drops table' do
        quietly { migration_context.up(1) }

        expect(ActiveRecord::Base.connection.tables).to include('some')

        quietly { migration_context.up(2) }

        expect(ActiveRecord::Base.connection.tables).not_to include('some')
      end
    end

    describe 'drop table sync' do
      it 'drops table' do
        migrations_dir = File.join(FIXTURES_PATH, 'migrations', 'dsl_drop_table_sync')
        quietly { ActiveRecord::MigrationContext.new(migrations_dir).up(1) }

        expect(ActiveRecord::Base.connection.tables).to include('some')

        quietly { ActiveRecord::MigrationContext.new(migrations_dir).up(2) }

        expect(ActiveRecord::Base.connection.tables).not_to include('some')
      end
    end

    describe 'drop table sync with sync_drops disabled' do
      around do |example|
        config = ActiveRecord::Base.connection_db_config.configuration_hash
        ActiveRecord::Base.establish_connection(config.merge(sync_drops: false))
        example.run
      ensure
        ActiveRecord::Base.establish_connection(config)
      end

      it 'drops table without SYNC' do
        migrations_dir = File.join(FIXTURES_PATH, 'migrations', 'dsl_drop_table_sync')
        quietly { ActiveRecord::MigrationContext.new(migrations_dir).up(1) }
        queries = []
        callback = ->(*, payload) { queries << payload[:sql] }

        ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
          quietly { ActiveRecord::MigrationContext.new(migrations_dir).up(2) }
        end

        expect(ActiveRecord::Base.connection.tables).not_to include('some')
        drops = queries.grep(/DROP TABLE/)
        expect(drops.size).to eq(1)
        expect(drops.first).not_to include('SYNC')
      end
    end

    describe 'add column' do
      let(:directory) { 'dsl_add_column' }
      it 'adds a new column' do
        subject

        current_schema = schema(model)

        expect(current_schema.keys.count).to eq(3)
        expect(current_schema).to have_key('id')
        expect(current_schema).to have_key('date')
        expect(current_schema).to have_key('new_column')
        expect(current_schema['id'].sql_type).to eq('UInt32')
        expect(current_schema['date'].sql_type).to eq('Date')
        expect(current_schema['new_column'].sql_type).to eq('Nullable(UInt64)')
      end
    end

    describe 'table and column comments' do
      let(:directory) { 'dsl_table_and_column_comments' }
      it 'creates with comments and supports change_*_comment' do
        subject

        create_sql = ActiveRecord::Base.connection.show_create_table('some')
        expect(create_sql).to include("`date` Date COMMENT 'Event date'")
        expect(create_sql).to include("COMMENT 'Stores some rows'")

        ActiveRecord::Base.connection.change_table_comment('some', 'New table comment')
        ActiveRecord::Base.connection.change_column_comment('some', 'value', 'Numeric value')

        updated_sql = ActiveRecord::Base.connection.show_create_table('some')
        expect(updated_sql).to include("COMMENT 'New table comment'")
        expect(updated_sql).to include("`value` UInt32 COMMENT 'Numeric value'")

        expect { ActiveRecord::Base.connection.change_column_comment('some', 'missing', 'x') }
          .to raise_error(ActiveRecord::ActiveRecordError, include('Cannot find column `missing`'))

        ActiveRecord::Base.connection.change_column_comment('some', 'missing', 'x', if_exists: true)
      end
    end

    describe 'add materialized column' do
      let(:directory) { 'dsl_add_materialized_column' }
      it 'adds a MATERIALIZED column and supports MATERIALIZE COLUMN backfill' do
        quietly { migration_context.up(1) }

        ActiveRecord::Base.connection.insert("INSERT INTO some (date, value) VALUES ('2024-01-01', 5)")

        quietly { migration_context.up(2) }

        expect(ActiveRecord::Base.connection.show_create_table('some')).to include('`value_doubled` UInt64 MATERIALIZED value * 2')

        expect { ActiveRecord::Base.connection.materialize_column('some', 'missing_column') }
          .to raise_error(ActiveRecord::ActiveRecordError, include('no column missing_column'))

        ActiveRecord::Base.connection.materialize_column('some', 'value_doubled')

        rows = ActiveRecord::Base.connection.execute('SELECT value, value_doubled FROM some')['data']
        expect(rows).to contain_exactly([5, 10])
      end
    end

    describe 'drop column' do
      let(:directory) { 'dsl_drop_column' }
      it 'drops column' do
        subject

        current_schema = schema(model)

        expect(current_schema.keys.count).to eq(1)
        expect(current_schema).to have_key('date')
        expect(current_schema['date'].sql_type).to eq('Date')
      end
    end

    context 'dictionary creation' do
      after do
        ActiveRecord::Base.connection.drop_dictionaries
      end

      context 'dsl with source_table' do
        let(:directory) { 'dsl_create_dictionary' }

        it 'creates a dictionary pointing at the current database' do
          subject

          expect(ActiveRecord::Base.connection.dictionaries).to include('some_dictionary')

          create_sql = ActiveRecord::Base.connection.show_create_dictionary('some_dictionary')
          expect(create_sql).to include('PRIMARY KEY key_id')
          expect(create_sql).to include('LAYOUT(HASHED())')
          expect(create_sql).to include('LIFETIME(MIN 300 MAX 600)')
          expect(create_sql).to include("DB '#{ActiveRecord::Base.connection.current_database}'")
        end

        it 'resolves values through the dictionary' do
          subject

          ActiveRecord::Base.connection.insert('INSERT INTO some_dictionary_source (key_id, value_id) VALUES (1, 42)')
          ActiveRecord::Base.connection.do_execute('SYSTEM RELOAD DICTIONARY some_dictionary', format: nil)

          value = ActiveRecord::Base.connection.select_value(
            "SELECT dictGetOrDefault('some_dictionary', 'value_id', toUInt64(1), toUInt64(0))"
          )

          expect(value.to_i).to eq(42)
        end
      end

      context 'dsl with raw source' do
        let(:directory) { 'dsl_create_dictionary_with_raw_source' }

        it 'keeps the source verbatim and supports column defaults' do
          subject

          create_sql = ActiveRecord::Base.connection.show_create_dictionary('raw_dictionary')

          expect(create_sql).to include("CLICKHOUSE(TABLE 'raw_dictionary_source')")
          expect(create_sql).to include('LAYOUT(FLAT())')
          expect(create_sql).to include("DEFAULT 'unknown'")
        end
      end
    end

    context 'function creation' do
      before do
        ActiveRecord::Base.connection.drop_functions
      end

      context 'plain' do
        let(:directory) { 'plain_function_creation' }
        it 'creates a function' do
          subject

          expect(ActiveRecord::Base.connection.functions).to match_array(['addFun', 'multFun'])
        end
      end

      context 'dsl' do
        let(:directory) { 'dsl_create_function' }
        it 'creates a function' do
          ActiveRecord::Base.connection.do_execute('CREATE FUNCTION forced_fun AS (x, k, b) -> k*x + b', format: nil)

          subject

          expect(ActiveRecord::Base.connection.functions).to match_array(['some_fun', 'forced_fun'])
          expect(ActiveRecord::Base.connection.show_create_function('forced_fun').chomp).to eq('CREATE OR REPLACE FUNCTION forced_fun AS (x, y) -> (x + y)')
        end
      end
    end
  end
end
