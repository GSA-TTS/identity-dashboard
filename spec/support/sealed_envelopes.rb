# The other end of app/javascript/hosted_forms/envelope.js. Seals the way the IdP does
# (app/services/sealed_envelope.rb in GSA-TTS/identity-idp), and opens the way a person's phone
# does, with the same library and none of the browser's code.
module SealedEnvelopes
  module_function

  def new_key
    OpenSSL::PKey::EC.generate('prime256v1')
  end

  # @return [Hash] the public half as a JWK, with the private half in it too if asked
  def jwk(key, private_half: false)
    members = %i[kty crv x y]
    members << :d if private_half
    JSON.parse(JSON::JWK.new(key).to_json, symbolize_names: true).slice(*members)
  end

  def kid(jwk)
    JSON::JWK.new(jwk).thumbprint
  end

  def notice_context(issuer:, subject:, about:, recipient:)
    ['login-notify/1', issuer, subject, 'status', about, recipient].join("\n")
  end

  def reply_context(issuer:, subject:, about:, device:)
    ['login-notify/reply/1', issuer, subject, about, device].join("\n")
  end

  # @param [Hash] recipient a public JWK
  # @param [OpenSSL::PKey::EC] signer
  def seal(body, recipient:, signer:, context:)
    once = new_key
    salt = SecureRandom.bytes(16)
    cipher = OpenSSL::Cipher.new('aes-256-gcm').encrypt
    cipher.key = content_key(once.dh_compute_key(public_key(recipient).public_key), salt, context)
    iv = cipher.random_iv
    cipher.auth_data = context
    ct = cipher.update(body.to_json) + cipher.final + cipher.auth_tag

    epk = once.public_key.to_octet_string(:uncompressed)
    envelope = { v: 1, epk: encode(epk), salt: encode(salt), iv: encode(iv), ct: encode(ct) }
    envelope.merge(sig: encode(sign(signer, signed_text(envelope, context))))
  end

  # @param [OpenSSL::PKey::EC] key
  # @param [Hash] sender a public JWK
  def open(envelope, key:, sender:, context:)
    envelope = envelope.to_h.symbolize_keys
    raise 'The signature is wrong' unless signed_by?(envelope, sender, context)

    epk, salt, iv, ct = envelope.values_at(:epk, :salt, :iv, :ct).map { |part| decode(part) }
    point = OpenSSL::PKey::EC::Point.new(key.group, OpenSSL::BN.new(epk, 2))
    cipher = OpenSSL::Cipher.new('aes-256-gcm').decrypt
    cipher.key = content_key(key.dh_compute_key(point), salt, context)
    cipher.iv = iv
    cipher.auth_tag = ct[-16..]
    cipher.auth_data = context
    JSON.parse(cipher.update(ct[0...-16]) + cipher.final, symbolize_names: true)
  end

  def digest(envelope)
    parts = envelope.to_h.symbolize_keys.values_at(:epk, :salt, :iv, :ct, :sig)
    encode(Digest::SHA256.digest(parts.join("\n")))
  end

  def encode(bytes)
    Base64.urlsafe_encode64(bytes, padding: false)
  end

  def decode(text)
    Base64.urlsafe_decode64(text)
  end

  def public_key(jwk)
    JSON::JWK.new(jwk).to_key
  end

  def content_key(secret, salt, context)
    OpenSSL::KDF.hkdf(secret, salt:, info: context, length: 32, hash: 'SHA256')
  end

  def signed_text(envelope, context)
    [context, *envelope.values_at(:epk, :salt, :iv, :ct)].join("\n")
  end

  # OpenSSL writes a signature as DER. An envelope has its two numbers, 32 bytes each.
  def sign(key, text)
    OpenSSL::ASN1.decode(key.sign('SHA256', text)).value
      .map { |number| number.value.to_s(2).rjust(32, "\x00".b) }.join
  end

  def signed_by?(envelope, sender, context)
    numbers = decode(envelope[:sig]).unpack('a32a32')
      .map { |half| OpenSSL::ASN1::Integer(OpenSSL::BN.new(half, 2)) }
    signature = OpenSSL::ASN1::Sequence(numbers).to_der
    public_key(sender).verify('SHA256', signature, signed_text(envelope, context))
  end
end
