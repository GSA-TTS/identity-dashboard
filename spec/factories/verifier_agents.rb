FactoryBot.define do
  factory :verifier_agent do
    team
    sequence(:name) { |n| "Sample Verifier #{n}" }
    sequence(:email) { |n| "verifier#{n}@agency.example.gov" }
    location_id { 'LOC-0001' }
    expires_at { 90.days.from_now }
    trained_on { 1.month.ago.to_date }
  end
end
