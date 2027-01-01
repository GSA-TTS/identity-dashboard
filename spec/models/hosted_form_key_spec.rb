require 'rails_helper'

describe HostedFormKey do
  let(:team) { create(:team) }
  let(:seal) { SealedEnvelopes.jwk(SealedEnvelopes.new_key) }
  let(:sign) { SealedEnvelopes.jwk(SealedEnvelopes.new_key) }

  def problems(**changes)
    described_class.new(team:, role: 'current', seal:, sign:, **changes).tap(&:validate)
      .errors.map(&:message)
  end

  it 'is named by its public half, whatever order that is written in' do
    key = create(:hosted_form_key, team:, seal: seal.to_a.reverse.to_h, sign:)

    expect(key.kid).to eq(SealedEnvelopes.kid(seal))
    expect(key.reload.public_halves).to eq('seal' => seal.stringify_keys,
                                           'sign' => sign.stringify_keys)
  end

  it 'refuses a private key out loud, and never saves it' do
    private_key = SealedEnvelopes.jwk(SealedEnvelopes.new_key, private_half: true)

    expect(private_key).to have_key(:d)
    expect(problems(seal: private_key).sole).to start_with('That has the private half')
    expect(problems(sign: private_key).sole).to start_with('That has the private half')
  end

  it 'refuses anything that is not a point on the curve' do
    [
      {}, [], 'text', nil, seal.except(:y), seal.merge(crv: 'P-384'), seal.merge(kty: 'RSA'),
      seal.merge(x: seal[:y]), seal.merge(x: 'AA'), seal.merge(extra: 'x'), seal.merge(x: 5)
    ].each do |junk|
      expect(problems(seal: junk)).to eq(
        ['That isn’t a key the portal can use. Make one on this page'],
      ), junk.inspect
    end
  end

  it 'refuses a key that is already doing something else' do
    spare = create(:hosted_form_key, team:, role: 'spare')

    [{ sign: seal }, { seal: spare.seal }, { sign: spare.seal }, { seal: spare.sign }]
      .each do |reused|
        expect(problems(**reused)).to eq(['That key is already in use. Make a new one'])
      end
    expect(problems).to be_empty
  end

  it 'outlives the account of whoever made it' do
    key = create(:hosted_form_key, team:, created_by: create(:user))
    key.created_by.destroy!

    expect(key.reload.created_by).to be_nil
  end

  it 'is one of two for a team' do
    spare = create(:hosted_form_key, team:, role: 'spare')
    current = create(:hosted_form_key, team:)

    expect(team.hosted_form_keys.in_order).to eq([current, spare])
    expect(problems).to_not be_empty
    expect(problems(role: 'third')).to_not be_empty
  end
end
