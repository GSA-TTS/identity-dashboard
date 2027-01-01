require 'rails_helper'
require 'open3'

# The portal has no JavaScript test runner. This runs the code that makes keys and opens what people
# send in Node, which has the same Web Crypto that a browser has. The other end is Ruby, so each
# side has to read what the other wrote.
describe 'app/javascript/hosted_forms' do
  let(:key) { { seal: SealedEnvelopes.new_key, sign: SealedEnvelopes.new_key } }
  let(:key_file) do
    private_halves = key.transform_values { |half| SealedEnvelopes.jwk(half, private_half: true) }
    { v: 1, kid: 'not worth believing', **private_halves }
  end
  let(:public_halves) { key.transform_values { |half| SealedEnvelopes.jwk(half) } }
  let(:kid) { SealedEnvelopes.kid(public_halves[:seal]) }

  # @return [Object] what the script returned, or { error:, reason: } if it threw
  def node(script, input = {})
    program = <<~JS
      const envelope = require('./app/javascript/hosted_forms/envelope');
      const keys = require('./app/javascript/hosted_forms/key_file');
      const submission = require('./app/javascript/hosted_forms/submission');
      const input = JSON.parse(require('fs').readFileSync(0, 'utf8'));
      const run = async () => { #{script} };
      run()
        .catch((error) => ({ error: error.message, reason: error.reason }))
        .then((result) => process.stdout.write(JSON.stringify(result)));
    JS
    out, err, status = Open3.capture3(
      { 'NODE_ENV' => 'test' }, 'node', '-r', '@babel/register', '-e', program,
      stdin_data: input.to_json, chdir: Rails.root.to_s
    )
    raise "node failed: #{err}" unless status.success?

    JSON.parse(out, symbolize_names: true)
  end

  describe 'the words on the page' do
    # rubocop:disable Style/FormatStringToken -- the placeholders are the page's own
    it 'puts in what someone wrote as it is' do
      written = "Pay $& or $' at %{time}"
      filled = node(<<~JS, { written: })
        const { fillIn } = require('./app/javascript/hosted_forms/page');
        return fillIn('“%{words}” on %{time}', { words: input.written, time: 'Monday' });
      JS

      expect(filled).to eq("“#{written}” on Monday")
    end
    # rubocop:enable Style/FormatStringToken

    it 'writes a date out, and leaves anything else as it came' do
      written = node(<<~JS)
        const { formatDate } = require('./app/javascript/hosted_forms/page');
        return ['1938-10-06', '2027-02-31', 'last week', 7].map((date) => formatDate(date));
      JS

      expect(written).to eq(['October 6, 1938', '2027-02-31', 'last week', '7'])
    end
  end

  describe 'keys' do
    it 'makes a key that the portal takes the public half of, and no more' do
      made = node(<<~JS)
        const file = await keys.makeKeyFile();
        return { file, halves: keys.publicHalves(file) };
      JS
      saved = build(:hosted_form_key, **made[:halves])

      expect(saved).to be_valid
      expect(saved.kid).to eq(made.dig(:file, :kid))
      expect(made[:halves].values.map(&:keys)).to all(eq(%i[kty crv x y]))
      expect(made[:file].values_at(:seal, :sign)).to all(include(:d))
    end

    it 'reads a key file, and works out its ID again' do
      read = node('return keys.readKeyFile(JSON.stringify(input));', key_file)

      expect(read).to eq(key_file.merge(kid:))
    end

    it 'leaves the private halves of a key made elsewhere behind' do
      halves = node('return keys.readPublicHalves(JSON.stringify(input));', key_file)

      expect(halves).to eq(**public_halves, kid:)
    end

    it 'does not take anything else for a key' do
      [
        {}, { v: 2, **key_file.except(:v) }, key_file.except(:sign),
        key_file.merge(public_halves), key_file.merge(seal: { kty: 'RSA', d: 'x' })
      ].each do |junk|
        expect(node('return keys.readKeyFile(JSON.stringify(input));', junk)).to have_key(:error)
      end
      expect(node("return keys.readKeyFile('PRIVATE KEY');")).to have_key(:error)
    end
  end

  describe 'what people send' do
    let(:form) { create(:hosted_form, :verified, :published) }
    let(:issuer) { form.service_provider.issuer }
    let(:idp) { FakeHostedFormsIdp.new }
    let(:answers) { { reason: 'Moved — 家', count: 2 } }
    let(:identity) { { given_name: 'FAKEY', family_name: 'MCFAKERSON' } }
    let(:sent) { idp.send_form(form.uuid, answers:, identity:) }
    let(:input) do
      {
        submission: sent.except(:phone), issuer:, jwks: idp.jwks, file: key_file,
        definition: form.latest_version.definition,
        messages: { messages: sent[:received], sent: sent[:sent] }, teamKeys: team_keys
      }
    end
    let(:team_keys) { [{ kid:, role: 'current', seal: public_halves[:seal] }] }
    let(:open) { <<~JS }
      const file = await keys.readKeyFile(JSON.stringify(input.file));
      const keyFiles = new Map([[file.kid, file]]);
      const opened = await submission.openSubmission({ ...input, keyFiles });
    JS

    before do
      stub_request(:any, /idp.example.com/).to_rack(idp)
      create(:hosted_form_key, team: form.team, **public_halves)
      client = HostedFormsClient.new(issuer)
      HostedFormKeyring.new(form.team).push
      client.publish(form.latest_version)
    end

    def reason_for(changes)
      node("#{open} return opened;", input.deep_merge(changes))[:reason]
    end

    it 'opens with the team’s key' do
      opened = node("#{open} return opened;", input)

      expect(opened).to include(isVerified: true, identity:)
      expect(opened[:answers]).to include(record: answers)
      expect(opened[:statement]).to include(sub: sent[:subject], aud: issuer)
    end

    it 'says which key it needs' do
      other = { seal: SealedEnvelopes.new_key, sign: SealedEnvelopes.new_key }
        .transform_values { |half| SealedEnvelopes.jwk(half, private_half: true) }

      expect(reason_for(file: other)).to eq('key')
    end

    it 'does not open what Login.gov’s statement does not match' do
      second = idp.send_form(form.uuid, answers: { reason: 'Someone else’s' }, identity:)

      [
        { submission: { statement: second[:statement] } },
        { submission: { subject: second[:subject] } },
        { submission: { id: second[:id] } },
        { submission: { device_jwk: second[:device_jwk] } },
        { submission: { envelopes: second[:envelopes] } },
        { submission: { identity_envelopes: second[:identity_envelopes] } },
        { submission: { identity_envelopes: nil } },
        { issuer: 'urn:gov:example:other' },
        { jwks: [] },
      ].each do |changes|
        expect(reason_for(changes)).to eq('statement'), changes.keys.inspect
      end
      expect(reason_for(definition: '{"fields":[]}')).to eq('form')
      # Login.gov can't be made to swear to something by a key of someone else's with the same name.
      idp.change_signing_key
      expect(reason_for(jwks: idp.jwks)).to eq('statement')
    end

    it 'only takes a statement that is one' do
      header, claims, signature = sent[:statement].split('.')
      plain = SealedEnvelopes.encode({ alg: 'none', typ: 'form-statement+jwt' }.to_json)
      other_type = SealedEnvelopes.encode({ alg: 'RS256', typ: 'JWT', kid: 'login-1' }.to_json)

      ["#{plain}.#{claims}.", "#{other_type}.#{claims}.#{signature}", "#{header}.#{claims}.",
       header, ''].each do |statement|
        expect(reason_for(submission: { statement: })).to eq('statement'), statement
      end
    end

    it 'reads a saved copy once Login.gov has stopped publishing the key, and says so' do
      saved = input.merge(jwks: [], isSavedCopy: true)

      expect(node("#{open} return opened;", saved)).to include(isVerified: false, identity:)
      expect(reason_for(**saved, issuer: 'urn:gov:example:other')).to eq('statement')
      forged = sent[:statement].sub(/\.[^.]+\z/, '.AAAA')
      expect(reason_for(isSavedCopy: true, submission: { statement: forged })).to eq('statement')
    end

    it 'writes back to the phone that sent it, with a copy that the team can read' do
      id = SecureRandom.uuid
      body = { kind: 'question', ask: 'Which month? — 家', replies: %w[May June] }
      message = node(<<~JS, input.merge(id:, body:))
        #{open}
        return submission.sealMessage(
          input.body, { ...input, answers: opened.answers, keyFiles });
      JS
      response = HostedFormsClient.new(issuer).send_message(sent[:id], id, **message)
      expect(response).to be_success
      idp.reply(sent, 'June', about: id)

      expect(idp.read_messages(sent)).to eq([body])
      thread = node(<<~JS, input)
        #{open}
        return submission.openMessages({ ...input, keyFiles });
      JS
      expect(thread.map { |each| each.slice(:isOurs, :body) }).to eq(
        [
          { isOurs: true, body: },
          { isOurs: false, body: { kind: 'reply', about: id, text: 'June' } },
        ],
      )
    end

    it 'shows that a message came even when it can’t be opened' do
      idp.reply(sent, 'June')
      sent[:received].first[:envelopes].transform_values! { |sealed| sealed.merge(ct: 'AAAA') }

      thread = node("#{open} return submission.openMessages({ ...input, keyFiles });", input)
      expect(thread.sole).to include(isOurs: false, body: nil)
    end
  end
end
