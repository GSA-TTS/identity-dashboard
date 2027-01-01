# Adds and removes an app's certificates, for the forms that have a certificate upload.
#
# A browser can't send a chosen file a second time. When a form comes back with an error, hidden
# fields hold the changes that aren't saved yet, so that they can be made again on the next try.
# See `service_providers/_unsaved_certificate_changes`.
module CertificateChanges
  CERTIFICATE_FIELDS = %i[cert remove_certificates unsaved_certs unsaved_removals].freeze

  private

  # Relies on CertsArePemsValidator for validation
  #
  # @param app [ServiceProvider, WizardStep]
  # @param fields [ActionController::Parameters] the values of CERTIFICATE_FIELDS
  def change_certificates(app, fields)
    upload = fields[:cert].presence&.read

    earlier_certs = repeat_earlier_changes(app, fields, upload)
    # Remove first, as a new certificate can have the same serial number as the one it replaces
    remove_certificates(app, fields[:remove_certificates])
    add_certificates(app, [upload])

    unsaved = Array(app.certs) & [*earlier_certs, upload]
    @unsaved_certs = unsaved.filter_map { |cert| pem_only(cert) }
  end

  # Makes the changes from earlier tries again. Leaves out the certificate in `upload`, as people
  # may choose the same file again.
  #
  # @return [Array<String>] the certificates that were added
  def repeat_earlier_changes(app, fields, upload)
    remove_certificates(app, fields[:unsaved_removals])
    certs = Array(fields[:unsaved_certs]).map { |cert| cert.delete("\r") } - [pem_only(upload)]
    add_certificates(app, certs)
    certs
  end

  # With nothing to add, this leaves `app.certs` alone. Changing it from nil to an empty list would
  # show up as a change in the app's version history.
  def add_certificates(app, certs)
    certs = certs.compact_blank
    return if certs.empty?

    app.certs ||= []
    app.certs.concat(certs)
  end

  def remove_certificates(app, serials)
    serials = Array(serials)
    serials.each { |serial| app.remove_certificate(serial) }
    @unsaved_removals = Array(@unsaved_removals) | serials
  end

  # @return [String, nil] the certificate without any text around it, or nil if it isn't valid
  def pem_only(cert)
    return unless cert&.include?('-----BEGIN CERTIFICATE-----')

    OpenSSL::X509::Certificate.new(cert).to_pem
  rescue OpenSSL::X509::CertificateError
    nil
  end
end
