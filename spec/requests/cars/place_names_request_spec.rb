describe 'Place names' do
  describe 'GET /cars/places/:place/name' do
    let(:place) { Place.create!(latitude: 50.92263, longitude: 1.40706) }
    let(:answer) { { status: 200, body: { name: '', address: { town: 'Springfield' } }.to_json } }

    before { stub_request(:get, %r{\Ahttps://nominatim\.openstreetmap\.org/reverse}).to_return(answer) }

    it 'forbids the name to a visitor' do
      get cars_place_name_path(place:)

      expect(response).to have_http_status(:forbidden)
      expect(a_request(:get, /nominatim/)).not_to have_been_made
    end

    it 'names the place after its town, once from Nominatim' do
      login_as_admin
      2.times { get cars_place_name_path(place:) }

      expect(response.body).to eq('Springfield')
      expect(a_request(:get, /nominatim/)).to have_been_made.once
    end

    context 'without an answer' do
      let(:answer) { { status: 200, body: { error: 'Unable to geocode' }.to_json } }

      it 'is empty' do
        login_as_admin
        get cars_place_name_path(place:)

        expect(response).to have_http_status(:ok)
        expect(response.body).to be_empty
      end
    end
  end
end
