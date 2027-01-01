# Forms a team writes for people to fill in on their phone. Publishing one sends a copy to the IdP.
# Nothing that people send is kept here, sealed or not. It goes from the IdP to the browser of a
# member of staff who has the key.
class CreateHostedForms < ActiveRecord::Migration[8.0]
  def change
    create_table :hosted_forms do |t|
      t.string :uuid, null: false
      t.references :service_provider, null: false, foreign_key: true
      t.string :name, null: false
      t.text :notice
      t.text :statement
      t.string :acr_values, null: false
      t.string :shares, array: true, null: false, default: []
      t.integer :retention_days, null: false
      t.boolean :sign_in_again, null: false, default: false
      t.datetime :retired_at
      t.timestamps

      t.index :uuid, unique: true
    end

    create_table :hosted_form_questions do |t|
      t.references :hosted_form, null: false, foreign_key: true, index: false
      t.integer :position, null: false
      t.string :kind, null: false
      t.string :name, null: false
      t.text :ask, null: false
      t.text :help
      t.string :options, array: true, null: false, default: []
      t.boolean :optional, null: false, default: false
      t.timestamps

      t.index %i[hosted_form_id name], unique: true
    end

    create_table :hosted_form_versions do |t|
      t.references :hosted_form, null: false, foreign_key: true, index: false
      t.integer :number, null: false
      t.text :definition, null: false
      t.string :acr_values, null: false
      t.string :prefill, array: true, null: false, default: []
      t.integer :retention_days, null: false
      t.boolean :sign_in_again, null: false
      t.references :published_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :confirmed_at
      t.timestamps

      t.index %i[hosted_form_id number], unique: true
    end

    create_table :hosted_form_keys do |t|
      t.references :group, null: false, foreign_key: true, index: false
      t.string :role, null: false
      t.json :seal, null: false
      t.json :sign, null: false
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :issuers, array: true, null: false, default: []
      t.timestamps

      t.index %i[group_id role], unique: true
    end
  end
end
