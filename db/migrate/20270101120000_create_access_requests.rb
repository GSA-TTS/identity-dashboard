# Requests from state and local governments without a .gov address
class CreateAccessRequests < ActiveRecord::Migration[8.0]
  def change
    create_table :access_requests do |t|
      t.string :email, null: false
      t.string :name, null: false
      t.string :job_title, null: false
      t.string :government_name, null: false
      t.string :state, null: false
      t.string :website, null: false
      t.text :project, null: false
      t.string :status, null: false, default: 'pending'
      t.text :question
      t.text :answer
      t.text :verification
      t.text :decline_reason
      t.references :user, type: :integer, foreign_key: { on_delete: :nullify }
      t.references :reviewer, type: :integer, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :decided_at

      t.timestamps
    end
    add_index :access_requests, :email,
              unique: true,
              where: "status IN ('pending', 'question_asked')",
              name: 'index_access_requests_on_email_when_undecided'
    add_index :access_requests, :status
  end
end
