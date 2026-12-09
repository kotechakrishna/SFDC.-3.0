import { LightningElement, wire, api, track } from 'lwc';
import getCountryNames from '@salesforce/apex/CountryMetadataController.getCountryNames';
import getRegionsForCountry from '@salesforce/apex/CountryMetadataController.getRegionsForCountry';

export default class CountryPicklist extends LightningElement {
    @track countryOptions = [];
    @track regionOptions = [];
    @api countryValue = '';
    @api regionValue = '';
    @api errorMessage = '';  // To hold the error message

    // Wire service to fetch the list of countries
    @wire(getCountryNames)
    wiredCountries({ error, data }) {
        if (data) {
            console.log('Countries fetched:', JSON.stringify(data));
            this.countryOptions = data.map(country => {
                return { label: country, value: country };
            });
        } else if (error) {
            console.error('Error fetching country names:', error);
        }
    }

    // Handle change of country selection
    handleCountryChange(event) {
        this.countryValue = event.detail.value;
        this.fetchRegionsForCountry(this.countryValue);
    }

    // Fetch regions for the selected country
    fetchRegionsForCountry(countryName) {
        getRegionsForCountry({ countryName })
            .then(data => {
                console.log('Regions fetched:', JSON.stringify(data));
                
                // Add the "None" option to the regions list
                this.regionOptions = [
                    { label: 'None', value: '' }, // "None" option with blank value
                    ...data.map(region => {
                        return { label: region, value: region };
                    })
                ];
    
                // Reset region when country changes, setting it to 'None' (blank)
                this.regionValue = ''; 
            })
            .catch(error => {
                console.error('Error fetching regions for country:', error);
                this.regionOptions = []; // Clear the options in case of an error
            });
    }
    

     
    handleRegionChange(event) {
        this.regionValue = event.detail.value;
    }

    
    validateFields() {
        this.errorMessage = '';  

        
        if (!this.countryValue || !this.regionValue) {
            this.errorMessage = 'Please select both country and region.';
            return false;
        }

        return true;
    }

    
    handleSubmit() {
        if (!this.validateFields()) {
            
            return false;
        }

        
        return true;
    }
}