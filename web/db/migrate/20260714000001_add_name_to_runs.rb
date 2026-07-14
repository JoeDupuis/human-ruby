class AddNameToRuns < ActiveRecord::Migration[8.1]
  def change
    add_column :runs, :name, :string, null: false, default: ""
  end
end
