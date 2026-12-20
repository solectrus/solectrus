describe 'Settings bonuses' do
  after { Bonus.delete_all }

  def period = %w[period_start period_end].map { find("input[name='bonus[#{it}]']").value }

  it 'keeps the length of the period, and gives the contract a year' do
    login_as_admin
    visit '/settings/bonuses/new'
    expect(period).to eq(%w[2022-05-01 2023-04-30])
    expect(page).to have_text('Senkt den Grundpreis')

    select 'Stromspeicher', from: 'bonus[assignment]'
    expect(period).to eq(%w[2022-05-01 2022-05-31])
    expect(page).to have_no_text('Senkt den Grundpreis').and have_text('Macht den Netzstrom dafür')

    fill_in 'bonus[period_start]', with: '2022-04-12'
    expect(period).to eq(%w[2022-04-12 2022-05-11])

    fill_in 'bonus[period_start]', with: '2022-02-01'
    expect(period).to eq(%w[2022-02-01 2022-02-28])

    select 'Vertrag', from: 'bonus[assignment]'
    expect(page).to have_text('Senkt den Grundpreis')
    expect(period).to eq(%w[2022-02-01 2023-01-31])

    select 'Stromspeicher', from: 'bonus[assignment]'
    expect(period).to eq(%w[2022-02-01 2022-02-28])

    fill_in 'bonus[period_end]', with: '2022-02-10'
    fill_in 'bonus[period_start]', with: '2022-03-01'
    expect(period).to eq(%w[2022-03-01 2022-03-10])

    fill_in 'bonus[amount]', with: '120'
    click_on 'Speichern'

    expect(page).to have_text('01.03.2022')
    expect(Bonus.sole).to have_attributes(category: 'battery', period_start: Date.new(2022, 3, 1), period_end: Date.new(2022, 3, 10))
  end
end
