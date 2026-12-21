describe Ui::Card::Component, type: :component do
  it 'renders the title and the content on a raised card' do
    render_inline(described_class.new(title: 'Log in').with_content('Form'))

    aggregate_failures do
      expect(page).to have_css('.bg-raised h1.text-title', text: 'Log in')
      expect(page).to have_css('.bg-raised', text: 'Form')
    end
  end

  it 'puts the icon in a circle of its tone, with a subtitle' do
    render_inline(described_class.new(title: 'Access', subtitle: 'An app asks for access.', icon: 'plug', tone: :attention))

    aggregate_failures do
      expect(page).to have_css('.rounded-full.bg-fill svg.fa-plug.text-attention-strong')
      expect(page).to have_css('p.text-muted', text: 'An app asks for access.')
    end
  end
end
