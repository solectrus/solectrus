# Every component of the Ui:: kit has a Lookbook preview, so Lookbook shows
# the whole kit. A preview counts when its Ruby file or one of its templates
# names the component. A part that only its parent renders is listed below,
# with the parent that shows it.
describe 'Lookbook previews of the Ui:: kit' do # rubocop:disable RSpec/DescribeClass
  rendered_by_parent = {
    'Ui::GroupedList::Cell::Component' => 'Ui::GroupedList, with_cell',
    'Ui::Tabs::Menu::Component' => 'Ui::Tabs, an item with menu:',
  }

  # Read once for all examples
  def self.previews = @previews ||= Rails.root.glob('spec/components/previews/**/*.{rb,slim}').map(&:read).join("\n") # rubocop:disable ThreadSafety/ClassInstanceVariable

  components = Rails.root.glob('app/components/ui/**/component.rb').map do |file|
    file.relative_path_from(Rails.root.join('app', 'components')).dirname.to_s.camelize.concat('::Component')
  end

  components.sort.each do |name|
    next if rendered_by_parent.key?(name)

    it "has a preview of #{name}" do
      expect(self.class.previews).to include(name), "Add a preview of #{name} in spec/components/previews (see the page Building a component in Lookbook)."
    end
  end

  # The pages of Lookbook (spec/components/docs) embed scenarios. Lookbook only
  # runs in development, so this checks that each embedded scenario exists.
  # Lookbook shows the scenarios between `@!group Name` and `@!endgroup` as one
  # scenario `name`, so a page can embed the group, not a scenario in it.
  def self.embeddable(preview) = (@embeddable ||= Hash.new { |hash, key| hash[key] = embeddable_scenarios(key) })[preview] # rubocop:disable ThreadSafety/ClassInstanceVariable

  def self.embeddable_scenarios(preview)
    source = Rails.root.join('spec', 'components', 'previews', "#{preview.underscore}.rb").read
    groups = source.scan(/@!group (.+?)\n(.*?)@!endgroup/m)
    grouped = groups.flat_map { |_, body| body.scan(/^  def (\w+)/).flatten }
    preview.constantize.examples - grouped + groups.map { |name, _| name.strip.parameterize(separator: '_') }
  end

  Rails.root.glob('spec/components/docs/**/*.md.erb').each do |page|
    page.read.scan(/embed (\w+), :(\w+)/).each do |preview, example|
      it "embeds the scenario #{example} of #{preview} in #{page.basename}" do
        expect(self.class.embeddable(preview)).to include(example)
      end
    end
  end
end
