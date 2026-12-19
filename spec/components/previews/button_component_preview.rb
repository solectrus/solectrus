# @label Button
# @logical_path components/actions
class ButtonComponentPreview < ViewComponent::Preview
  # @!group Overview

  # @param label
  def primary(label: 'Save')
    render Ui::Button::Component.new(label:, icon: 'check', href: '#')
  end

  # An icon alone is a circle, like the save button in the head of a sheet
  def primary_icon
    render Ui::Button::Component.new(icon: 'check', href: '#', title: 'Save')
  end

  # The last action of a page on a phone, as wide as its container
  # @display max_width 390px
  def primary_large
    render Ui::Button::Component.new(label: 'Understood', href: '#', size: :large)
  end

  # @param label
  # @param icon select [pencil, trash, xmark, gear, plus]
  def secondary(label: 'Edit', icon: 'pencil')
    render Ui::Button::Component.new(style: :secondary, label:, icon:, href: '#')
  end

  # A bare icon, like the trash icon of a form on the desktop
  def secondary_icon
    render Ui::Button::Component.new(style: :secondary, icon: 'trash', href: '#', title: 'Delete')
  end

  # An action that removes something
  def danger
    render Ui::Button::Component.new(style: :danger, label: 'Dismiss all', icon: 'xmark', href: '#')
  end

  # In the head of a list, beside its filter
  def control_icon
    render Ui::Button::Component.new(style: :control, icon: 'map', href: '#', title: 'Map')
  end

  # A gray text whose ground shows on hover, like a link beside a title
  def quiet
    render Ui::Button::Component.new(style: :quiet, label: 'Places', href: '#')
  end

  # Beside a chart
  def chart
    render_with_template
  end

  # @!endgroup

  # @label Playground
  # @param label
  # @param icon select [none, check, pencil, trash, xmark, gear, plus]
  # @param style select [primary, secondary, danger, chart, control]
  # @param size select [default, large]
  # @display max_width 390px
  def playground(label: 'Save', icon: 'check', style: 'primary', size: 'default')
    render Ui::Button::Component.new(href: '#', label: label.presence, icon: (icon unless icon == 'none'), style: style.to_sym, size: size.to_sym, title: label.presence || icon)
  end
end
