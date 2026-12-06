# A ratchet for the design system (see spec/support/styling_audit.rb). The
# classes that bypass the tokens become fewer. A count goes up only for a
# reason that the commit names, like a picture of its own in a new feature.
# When a migration lowers a count, the baseline must follow, so the gain stays:
#
#   UPDATE_BASELINE=1 bin/rspec spec/design_system
#
# A folder that reached zero leaves the baseline. Any new class of these kinds
# there fails.
describe 'Design system styling' do # rubocop:disable RSpec/DescribeClass
  StylingAudit.write_baseline(StylingAudit.counts) if ENV['UPDATE_BASELINE']

  (StylingAudit.baseline.keys | StylingAudit.counts.keys).sort.each do |folder|
    it "keeps #{folder} at its baseline" do
      expect(StylingAudit.counts.fetch(folder, {})).to eq(StylingAudit.baseline.fetch(folder, {})),
                                                      "#{folder} moved away from its baseline. A count above it needs a token or a Ui:: " \
                                                      'component instead, or a reason (see docs/conventions.md). A new ' \
                                                      'count needs UPDATE_BASELINE=1 bin/rspec spec/design_system.'
    end
  end
end
