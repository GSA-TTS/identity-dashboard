require 'rails_helper'

describe HostedFormPublisher do
  let(:form) { create(:hosted_form, :with_question) }
  let(:team) { form.team }
  let(:user) { create(:user) }
  let(:issuer) { form.service_provider.issuer }
  let(:idp) { FakeHostedFormsIdp.new }
  let!(:key) { create(:hosted_form_key, team:) }

  before { stub_request(:any, /idp.example.com/).to_rack(idp) }

  def publish
    described_class.new(form.reload, user:).publish
  end

  def answer_with(status, body)
    idp.outage = [status, body]
  end

  it 'gives the IdP the team’s keys and then the version' do
    spare = create(:hosted_form_key, team:, role: 'spare')

    expect(publish).to have_attributes(result: :published, published?: true)

    version = form.reload.latest_version
    expect(idp.requests).to eq([%w[PUT form_keys], ['PUT', 'forms', form.uuid]])
    expect(idp.keys.fetch(issuer).pluck(:kid)).to eq([key.kid, spare.kid])
    expect(idp.forms.fetch(form.uuid)).to eq(
      issuer:, retired: false, versions: { 1 => version.to_push.deep_symbolize_keys },
    )
    expect(version).to have_attributes(published_by: user, confirmed_at: be_present)
    expect(key.reload.issuers).to eq([issuer])
    expect(form.status).to eq('published')
  end

  it 'keeps what was published and adds to it' do
    publish
    first = form.reload.latest_version.definition
    expect(publish).to have_attributes(result: :unchanged, published?: false)

    form.questions.first.update!(ask: 'Something else?')
    publish

    expect(form.reload.published_versions.pluck(:number)).to eq([1, 2])
    expect(form.published_versions.first.definition).to eq(first)
    expect(idp.forms.fetch(form.uuid)[:versions].keys).to eq([1, 2])
  end

  it 'sends nothing without a key or a question' do
    key.destroy!
    expect(publish.result).to eq(:no_key)

    create(:hosted_form_key, team:)
    form.questions.destroy_all
    expect(publish.result).to eq(:no_questions)

    expect(idp.requests).to be_empty
    expect(form.reload).to_not be_published
  end

  it 'says why the IdP refused, and uses the number again' do
    answer_with(422, { error: 'invalid', errors: { acr_values: ['asks for too much'] } })
    expect(publish).to have_attributes(result: :refused, problems: ['Acr values asks for too much'])
    expect(form.reload).to_not be_published

    answer_with(404, { error: 'unknown_issuer' })
    expect(publish.result).to eq(:unknown_issuer)

    idp.outage = nil
    publish
    expect(form.reload.latest_version.number).to eq(1)
  end

  # The IdP may have taken it before it went quiet, so people may already have this version.
  it 'sends the same version again after an answer got lost' do
    answer_with(503, {})
    expect(publish.result).to eq(:unconfirmed)
    expect(form.reload.status).to eq('unconfirmed')

    idp.outage = nil
    expect(publish.result).to eq(:published)
    expect(form.reload.published_versions.pluck(:number)).to eq([1])
    expect(form.status).to eq('published')
  end

  it 'publishes what changed after an answer got lost as another version' do
    answer_with(503, {})
    publish
    idp.outage = nil
    form.questions.first.update!(ask: 'Something else?')

    expect(publish.result).to eq(:published)
    expect(form.reload.latest_version.number).to eq(2)
  end

  describe '#retire' do
    before { publish }

    it 'tells the IdP first' do
      answer_with(503, {})
      expect(described_class.new(form, user:).retire).to be(false)
      expect(form.reload.status).to eq('published')

      idp.outage = nil
      expect(described_class.new(form, user:).retire).to be(true)
      expect(form.reload.status).to eq('retired')
      expect(idp.forms.fetch(form.uuid)[:retired]).to be(true)
    end

    it 'can be undone by publishing the same version again' do
      described_class.new(form.reload, user:).retire

      expect(publish.result).to eq(:published)
      expect(form.reload.status).to eq('published')
      expect(idp.forms.fetch(form.uuid)[:retired]).to be(false)
      expect(form.published_versions.count).to eq(1)
    end
  end
end
