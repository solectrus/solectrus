describe Ui::CountBadge::Component, type: :component do
  it 'renders the count' do
    render_inline(described_class.new(count: 3))

    expect(page).to have_css('span.bg-danger.h-4', text: '3')
  end

  it 'renders a medium circle for a cell' do
    render_inline(described_class.new(count: 12, size: :medium))

    expect(page).to have_css('span.h-5', text: '12')
  end

  it 'renders nothing for zero' do
    render_inline(described_class.new(count: 0))

    expect(page).to have_no_css('span')
  end

  it 'renders the large size' do
    render_inline(described_class.new(count: 2, size: :large))

    expect(page).to have_css('span.h-7.text-callout', text: '2')
  end
end
