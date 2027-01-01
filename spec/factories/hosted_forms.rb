FactoryBot.define do
  factory :hosted_form do
    transient { team { association(:team) } }

    service_provider { association(:service_provider, :with_oidc_pkce, team:, ial: 2) }
    sequence(:name) { |n| "Sample form #{n}" }
    acr_values { HostedForm::ACCOUNT }
    retention_days { 30 }

    trait :verified do
      acr_values { HostedForm::VERIFIED }
      shares { %w[full_name social_security_number email] }
    end

    trait :with_question do
      questions { [association(:hosted_form_question, hosted_form: instance)] }
    end

    trait :published do
      with_question
      after(:create) do |hosted_form|
        create(:hosted_form_version, hosted_form:, **hosted_form.to_version.symbolize_keys)
      end
    end
  end

  factory :hosted_form_question do
    hosted_form
    kind { 'text' }
    sequence(:ask) { |n| "Sample question #{n}" }
  end

  factory :hosted_form_version do
    hosted_form
    sequence(:number)
    confirmed_at { Time.zone.now }
  end

  factory :hosted_form_key do
    team
    role { 'current' }
    seal { SealedEnvelopes.jwk(SealedEnvelopes.new_key) }
    sign { SealedEnvelopes.jwk(SealedEnvelopes.new_key) }
  end
end
