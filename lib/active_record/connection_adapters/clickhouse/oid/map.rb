# frozen_string_literal: true

module ActiveRecord
  module ConnectionAdapters
    module Clickhouse
      module OID # :nodoc:
        class Map < Type::Value # :nodoc:
          attr_reader :key_type, :value_type

          def initialize(sql_type)
            types = sql_type.match(/Map\((.+),\s?(.+)\)/).captures

            @key_type = cast_type(types.first)
            @value_type = cast_type(types.last)
          end

          def type
            :map
          end

          def cast(value)
            value
          end

          def deserialize(value)
            if value.is_a?(::Hash)
              value.map { |k, item| [k.to_s, deserialize(item)] }.to_h
            elsif value.is_a?(::Array)
              value.map { |item| deserialize(item) }
            else
              return value if value.nil?
              return value if already_deserialized?(value)

              case @value_type
                when :integer
                  value.to_i
                when :float
                  value.to_f
                when :boolean
                  ActiveRecord::Type::Boolean.new.cast(value)
                when :datetime
                  ::DateTime.parse(value)
                when :date
                  ::Date.parse(value)
              else
                super
              end
            end
          end

          def serialize(value)
            if value.is_a?(::Hash)
              value.map { |k, item| [k.to_s, serialize(item)] }.to_h
            elsif value.is_a?(::Array)
              value.map { |item| serialize(item) }
            else
              return value if value.nil?
              case @value_type
                when :integer
                  value.to_i
                when :float
                  value.to_f
                when :boolean
                  ActiveRecord::Type::Boolean.new.serialize(value)
                when :datetime
                  DateTime.new.serialize(value)
                when :date
                  Date.new.serialize(value)
                when :string
                  value.to_s
              else
                super
              end
            end
          end

          private

          # JSON responses can already contain parsed Date/DateTime objects, and
          # re-parsing those raises instead of being a no-op.
          def already_deserialized?(value)
            (@value_type == :date && value.is_a?(::Date)) ||
              (@value_type == :datetime && (value.is_a?(::DateTime) || value.is_a?(::Time)))
          end

          def cast_type(type)
            return type if type.nil?

            case type
            when /U?Int\d+/
              :integer
            when /Float\d+/
              :float
            when /Bool/
              :boolean
            when /DateTime/
              :datetime
            when /Date/
              :date
            when /Array\(.*\)/
              type
            else
              :string
            end
          end

          def quote(value, type)
            case cast_type(type)
            when :string
              "'#{value}'"
            when :integer, :float
              value
            when :boolean
              value ? 1 : 0
            when :datetime, :date
              "'#{value.iso8601}'"
            when /Array\(.*\)/
              sub_type = type.match(/Array\((.+)\)/).captures.first
              "[#{value.map { |v| quote(v, sub_type) }.join(', ')}]"
            else
              value
            end
          end
        end
      end
    end
  end
end
