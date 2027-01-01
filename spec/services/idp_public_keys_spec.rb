require 'rails_helper'

RSpec.describe IdpPublicKeys do
  before { Rails.cache.clear }

  let(:public_keys) do
    3.times.map do
      OpenSSL::PKey::RSA.new(2048).public_key
    end
  end

  before do
    stub_request(:get, 'http://idp.example.com/.well-known/openid-configuration')
      .to_return(body: {
        jwks_uri: 'http://idp.example.com/certs',
      }.to_json)

    stub_request(:get, 'http://idp.example.com/certs')
      .to_return(body: {
        keys: public_keys.map { |key| JSON::JWK.new(key) },
      }.to_json)
  end

  describe '.all' do
    before do
      allow(Rails).to receive_message_chain(:configuration, :oidc, :[])
        .and_return('http://idp.example.com')
    end

    it 'caches the response from the IDP' do
      3.times { IdpPublicKeys.all }

      expect(a_request(:get, 'http://idp.example.com/.well-known/openid-configuration'))
        .to have_been_requested.once
      expect(a_request(:get, 'http://idp.example.com/certs'))
        .to have_been_requested.once
    end
  end

  describe '.jwks' do
    let(:certs) { a_request(:get, 'http://idp.example.com/certs') }

    before { allow(Rails.configuration).to receive(:oidc).and_return('idp_url' => 'http://idp.example.com') }

    it 'asks the IdP again only for a key that it does not know' do
      known = JSON::JWK.new(public_keys.first)[:kid]

      expect(IdpPublicKeys.jwks.pluck(:kid)).to include(known)
      expect(IdpPublicKeys.jwks(including: known).size).to eq(3)
      expect(certs).to have_been_made.once

      new_key = JSON::JWK.new(OpenSSL::PKey::RSA.new(2048).public_key)
      stub_request(:get, 'http://idp.example.com/certs')
        .to_return(body: { keys: [new_key] }.to_json)
      expect(IdpPublicKeys.jwks(including: new_key[:kid]).pluck(:kid)).to eq([new_key[:kid]])
      expect(IdpPublicKeys.jwks.pluck(:kid)).to eq([new_key[:kid]])
      expect(certs).to have_been_made.twice
    end
  end

  subject(:loader) { IdpPublicKeys.new(idp_url: 'http://idp.example.com') }

  describe '#load_all' do
    it 'loads from the IDP' do
      expect(loader.load_all.map { |jwk| jwk.to_key.to_pem }).to eq(public_keys.map(&:to_pem))
    end
  end
end
