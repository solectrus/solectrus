describe Ui::Loading::Component, type: :component do
  subject(:rendered) { render_inline(described_class.new) }

  it 'draws three dots that a screen reader skips' do
    expect(rendered.css('svg[aria-hidden="true"] circle.loading-dot').size).to eq(3)
  end

  it 'tells a screen reader that the content loads' do
    expect(rendered.at_css('[role="status"]').text.strip).to eq('Loading …')
  end
end
