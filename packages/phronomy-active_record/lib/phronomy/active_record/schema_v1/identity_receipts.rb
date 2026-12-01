# frozen_string_literal: true

module PhronomyActiveRecord
  module Persistence
    module IdentityReceiptSchema
      TABLE = :phronomy_agent_identity_receipts
      INDEX = "idx_phronomy_agent_identity_receipts_agent_id"

      def self.apply!(connection)
        connection.create_table(TABLE, id: false, if_not_exists: true) do |table|
          table.string :agent_id, null: false
          table.integer :revision, null: false
          table.text :receipt_json, null: false
        end
        connection.add_index(TABLE, :agent_id, name: INDEX, unique: true, if_not_exists: true)
      end
    end
  end
end
