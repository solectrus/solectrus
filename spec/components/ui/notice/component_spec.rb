describe Ui::Notice::Component, type: :component do
  it 'renders an informing hint with its icon' do
    render_inline(described_class.new.with_content('The request comes from this device.'))

    aggregate_failures do
      expect(page).to have_css('[role="status"].bg-selected.rounded-tile', text: 'The request comes from this device.')
      expect(page).to have_css('svg.fa-circle-info')
    end
  end

  {
    attention: %w[bg-fill fa-triangle-exclamation.text-attention-strong],
    danger: %w[bg-signal-negative-soft fa-circle-exclamation],
  }.each do |tone, (css_class, icon_class)|
    it "renders the tone #{tone}" do
      render_inline(described_class.new(tone:).with_content('Text'))

      expect(page).to have_css(".#{css_class} svg.#{icon_class}")
    end
  end

  it 'spans the width as a banner, with an action' do
    render_inline(described_class.new(banner: true)) do |notice|
      notice.with_action { '<a href="/settings">Settings</a>'.html_safe }
      'Text'
    end

    aggregate_failures do
      expect(page).to have_css('[role="status"]:not(.rounded-tile)')
      expect(page).to have_link('Settings', href: '/settings')
    end
  end

  it 'keeps its corners on a phone as a banner of the desktop' do
    render_inline(described_class.new(banner: :desktop).with_content('Text'))

    expect(page).to have_css('.rounded-tile.lg\:rounded-none')
  end
end
