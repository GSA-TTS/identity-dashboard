# Named employees a team's agency has authorized to verify people in person
# with the Login with America app. The IdP receives the roster by a push.
class CreateVerifierAgents < ActiveRecord::Migration[8.0]
  def change
    create_table :verifier_agents do |t|
      t.string :uuid, null: false
      t.references :group, null: false, foreign_key: true
      t.string :name, null: false
      t.string :email
      t.string :login_uuid
      t.string :location_id, null: false
      t.datetime :expires_at, null: false
      t.date :trained_on, null: false
      t.references :created_by, foreign_key: { to_table: :users }
      t.boolean :linked
      t.datetime :pushed_at
      t.timestamps
    end
    add_index :verifier_agents, :uuid, unique: true
  end
end
