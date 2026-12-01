describe Ui::Button::Component, type: :component do
  it 'renders a link with its label' do
    render_inline(described_class.new(href: '/login', label: 'Log in', data: { turbo: false }))

    link = page.find('a[href="/login"]', text: 'Log in')
    aggregate_failures do
      expect(link['data-turbo']).to eq('false')
      expect(link[:class]).to include('bg-accent')
    end
  end

  it 'puts the classes of the caller before its look' do
    render_inline(described_class.new(href: '/', label: 'Home', class: 'text-lg'))

    expect(page.find('a')[:class]).to start_with('text-lg')
  end

  it 'renders a button in a form of its own' do
    render_inline(described_class.new(href: '/reset', label: 'Reset', type: :button, method: :delete))

    aggregate_failures do
      expect(page).to have_css('form[action="/reset"] input[name="_method"][value="delete"]', visible: :all)
      expect(page).to have_button('Reset')
    end
  end

  it 'renders a submit button with an icon alone and an HTML title' do
    render_inline(described_class.new(type: :submit, icon: 'trash', style: :secondary, title: 'Delete'))

    button = page.find('button[type="submit"][title="Delete"]')
    aggregate_failures do
      expect(button).to have_css('.fa-trash.w-8')
      expect(button[:class]).to include('hover:scale-125')
      expect(button).to have_no_css('span')
    end
  end

  it 'underlines a secondary label' do
    render_inline(described_class.new(href: '/', label: 'More', style: :secondary))

    expect(page.find('a')[:class]).to include('underline')
  end

  it 'makes a primary icon alone a circle' do
    render_inline(described_class.new(type: :submit, icon: 'check', title: 'Save'))

    expect(page.find('button')[:class]).to include('rounded-full', 'bg-accent')
  end

  it 'makes a large primary button as wide as its container' do
    render_inline(described_class.new(href: '/', label: 'Understood', size: :large))

    expect(page.find('a')[:class]).to include('w-full', 'h-12')
  end

  it 'paints a danger button red' do
    render_inline(described_class.new(type: :button, href: '/dismiss', label: 'Dismiss all', icon: 'xmark', style: :danger))

    expect(page.find('button')[:class]).to include('text-signal-negative')
  end

  {
    chart: 'bg-fill',
  }.each do |style, css_class|
    it "gives the style #{style} its look" do
      render_inline(described_class.new(href: '/', icon: 'expand', style:, title: 'Zoom'))

      expect(page.find('a')[:class]).to include(css_class)
    end
  end

  # A caller that builds its own element takes the same look
  describe '.classes' do
    it 'gives the classes of a button with its look' do
      classes = described_class.classes(style: :chart, icon_only: true).join(' ')

      expect(classes).to include('touch-target', 'size-8', 'rounded-full', 'focus-ring')
    end

    it 'gives the look alone' do
      expect(described_class.look(:chart)).to include('h-8', 'rounded-full')
      expect(described_class.look(:chart)).not_to include('touch-target')
    end
  end
end
