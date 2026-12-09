describe Banner::Registration::Component, type: :component do
  subject(:component) { described_class.new(registration_status:, admin:) }

  let(:registration_status) { 'unregistered' }

  context 'when admin' do
    let(:admin) { true }

    it 'renders the banner' do
      result = render_inline(component)

      expect(result.to_html).to include('This SOLECTRUS installation is not registered yet')
      expect(result.to_html).to include('Register now')
    end

    # A screen reader names the x by its title
    it 'names the x' do
      render_inline(component)

      expect(page).to have_link('Remind me later', href: '/registration/snooze')
    end

    # The status can change between ApplicationHelper#banner? and the render
    context 'with a status that has no text' do
      let(:registration_status) { 'complete' }

      it { expect { render_inline(component) }.not_to raise_error }
    end
  end

  context 'when not admin' do
    let(:admin) { false }

    it 'renders the banner' do
      result = render_inline(component)

      expect(result.to_html).to include(I18n.t('layout.login'))
    end
  end
end
