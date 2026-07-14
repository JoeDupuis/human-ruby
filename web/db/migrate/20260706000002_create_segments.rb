class CreateSegments < ActiveRecord::Migration[8.1]
  def change
    create_table :segments do |t|
      t.references :run, null: false, foreign_key: true
      t.string :token, null: false
      t.integer :position, null: false
      t.string :dispatch_id, null: false
      t.string :status, null: false, default: "open"
      t.string :edit_url
      t.string :item_id
      t.string :permission_id
      t.string :claimant_id
      t.datetime :claimed_at
      t.datetime :submitted_at
      t.string :outcome
      t.text :comment
      t.timestamps
    end
    add_index :segments, :token, unique: true
    add_index :segments, :dispatch_id, unique: true
    add_index :segments, :status
  end
end
