# frozen_string_literal: true

class CreateSomeDictionary < ActiveRecord::Migration[7.1]
  def up
    create_table :some_dictionary_source, id: false, options: 'MergeTree ORDER BY (key_id)' do |t|
      t.column :key_id, 'UInt64', null: false
      t.column :value_id, 'UInt64', null: false
    end

    create_dictionary :some_dictionary,
                      primary_key: :key_id,
                      source_table: :some_dictionary_source,
                      layout: 'HASHED()',
                      lifetime: 'MIN 300 MAX 600' do |d|
      d.column :key_id, 'UInt64'
      d.column :value_id, 'UInt64'
    end
  end
end
