class CreateTerminalEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :terminal_events do |t|
      t.references :run, null: false, foreign_key: true
      t.string :kind, null: false, default: "stdout"
      t.text :body, null: false, default: ""
      t.timestamps
    end
  end
end
