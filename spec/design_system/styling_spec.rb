# A ratchet for the design system (see spec/support/styling_audit.rb). The
# classes that bypass the tokens may only become fewer. When a migration
# lowers a count, the baseline must follow, so the gain stays:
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
                                                      'component instead (see docs/conventions.md). A count below it needs ' \
                                                      'UPDATE_BASELINE=1 bin/rspec spec/design_system to keep the gain.'
    end
  end
end
