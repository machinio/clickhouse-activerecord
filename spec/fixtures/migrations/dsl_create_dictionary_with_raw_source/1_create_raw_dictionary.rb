# frozen_string_literal: true

class CreateRawDictionary < ActiveRecord::Migration[7.1]
  def up
    create_table :raw_dictionary_source, id: false, options: 'MergeTree ORDER BY (key_id)' do |t|
      t.column :key_id, 'UInt64', null: false
      t.column :label, 'String', null: false
    end

    create_dictionary :raw_dictionary,
                      primary_key: :key_id,
                      source: "CLICKHOUSE(TABLE 'raw_dictionary_source')",
                      layout: 'FLAT()',
                      lifetime: '0',
                      if_not_exists: true do |d|
      d.column :key_id, 'UInt64'
      d.column :label, 'String', default: 'unknown'
    end
  end
end
