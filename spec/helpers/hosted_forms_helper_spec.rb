require 'rails_helper'

describe HostedFormsHelper do
  describe '#hosted_form_time' do
    it 'gives the time in UTC, and says so' do
      time = Time.iso8601('2027-01-01T20:05:00-05:00')

      expect(helper.hosted_form_time(time)).to eq('January 2, 2027 at 1:05 AM UTC')
      expect(helper.hosted_form_date(time)).to eq('January 2, 2027')
    end
  end
end
