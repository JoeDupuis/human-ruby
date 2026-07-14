class CreateRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :runs do |t|
      t.string :token, null: false
      t.text :source, null: false
      t.string :visibility, null: false, default: "private"
      t.string :status, null: false, default: "queued"
      t.integer :segment_steps, null: false, default: 0
      t.integer :exit_code
      t.text :error
      t.string :owner_id, null: false
      t.timestamps
    end
    add_index :runs, :token, unique: true
  end
end
