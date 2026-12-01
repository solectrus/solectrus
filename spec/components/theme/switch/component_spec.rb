describe Theme::Switch::Component, type: :component do
  subject(:component) { described_class.new(name: 'theme', controller: 'theme--selector--component', cell:) }

  let(:cell) { false }

  before do
    render_inline(component) do |switch|
      switch.with_option(value: 'dark', title: 'Dark') { 'D' }
      switch.with_option(value: 'light', title: 'Light') { 'L' }
    end
  end

  it 'connects the form to the controller of the caller and the slide' do
    form = page.find('form')

    expect(form['data-controller']).to eq('theme--selector--component segment-slide')
    expect(form['data-action']).to eq('click->segment-slide#move')
  end

  it 'renders a radio per option, with the action named like its value' do
    radio = page.find('label[title="Dark"] input[type="radio"][name="theme"][value="dark"]', visible: :all)

    expect(radio['data-action']).to eq('theme--selector--component#dark')
    expect(radio['data-theme--selector--component-target']).to eq('input')
    expect(radio['aria-label']).to eq('Dark')
    expect(page).to have_css('label[title="Light"][data-segment-slide-target="segment"]', text: 'L')
  end

  context 'with cell: true' do
    let(:cell) { true }

    it 'has the size of a segmented control' do
      expect(page).to have_css('form.rounded-control label.h-7.rounded-segment', count: 2)
    end
  end
end
