FactoryBot.define do
  factory :access_request do
    sequence(:email) { |n| "clerk#{n}@springfield.example.org" }
    name { 'Robin Park' }
    job_title { 'City clerk' }
    government_name { 'City of Springfield' }
    state { 'Oregon' }
    website { 'https://www.springfield.example.org' }
    project { 'Sign-in for paying water bills' }

    trait :question_asked do
      status { 'question_asked' }
      question { 'Which department is this for?' }
    end

    trait :approved do
      status { 'approved' }
      verification { 'Called the number on the city website' }
      decided_at { Time.current }
      user { association(:user, email:) }
    end

    trait :declined do
      status { 'declined' }
      decline_reason { 'We could not reach your office' }
      decided_at { Time.current }
    end
  end
end
