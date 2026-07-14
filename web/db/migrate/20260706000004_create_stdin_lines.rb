class CreateStdinLines < ActiveRecord::Migration[8.1]
  def change
    create_table :stdin_lines do |t|
      t.references :run, null: false, foreign_key: true
      t.string :body, null: false, default: ""
      t.boolean :eof, null: false, default: false
      t.datetime :consumed_at
      t.timestamps
    end
    add_index :stdin_lines, [:run_id, :consumed_at]
  end
end
