describe Ui::LogoMark::Component, type: :component do
  before { render_inline(described_class.new(class: 'size-5 fill-current', preserveAspectRatio: 'xMidYMid slice')) }

  it 'renders the mark as decoration' do
    expect(page).to have_css('svg.size-5.fill-current[aria-hidden="true"] path[d^="m747.775"]', visible: :all)
  end

  it 'passes the options to the svg' do
    expect(rendered_content).to include('viewBox="0 0 1200 1200"', 'preserveAspectRatio="xMidYMid slice"')
  end
end
