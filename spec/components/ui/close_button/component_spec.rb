describe Ui::CloseButton::Component, type: :component do
  it 'renders a button with its action' do
    render_inline(described_class.new(label: 'Close', data: { action: 'sheet#close' }))

    expect(page).to have_css('button[type="button"][aria-label="Close"][data-action="sheet#close"] svg.fa-xmark')
  end

  it 'renders a link' do
    render_inline(described_class.new(label: 'Close', href: '/back'))

    expect(page).to have_link(href: '/back', title: 'Close')
  end
end
