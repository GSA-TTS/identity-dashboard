namespace :dashboard do
  desc 'List when the certificates of each service provider expire, soonest first'
  task check_certificates: :environment do
    certificates = ServiceProvider.all.flat_map do |sp|
      sp.certificates.map { |certificate| [certificate, sp.issuer] }
    end

    puts "\nExpiration                Issuer"
    certificates.sort_by { |certificate, _issuer| certificate.not_after }
      .each do |certificate, issuer|
        # A certificate that can't be read has no expiration
        expiration = certificate.expiration_time_to_colorized_s || 'Unreadable certificate'
        puts "#{expiration}   #{issuer}"
      end
  end
end
