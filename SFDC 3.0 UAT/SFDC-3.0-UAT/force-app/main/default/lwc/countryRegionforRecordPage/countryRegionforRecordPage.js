import { LightningElement, track, wire, api } from 'lwc';
import { getRecord, updateRecord } from 'lightning/uiRecordApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getCountryNames from '@salesforce/apex/CountryMetadataController.getCountryNames';
import getRegionsForCountry from '@salesforce/apex/CountryMetadataController.getRegionsForCountry';

// Define the fields to retrieve and update from the Account object
import COUNTRY_FIELD from '@salesforce/schema/Account.Country__c';
import REGION_FIELD from '@salesforce/schema/Account.Region2__c';

export default class CountryRegionforRecordPage extends LightningElement {
    @api recordId; // Holds the record ID
    @track countryOptions = [];
    @track regionOptions = [];
    @track countryValue = '';
    @track regionValue = '';
    @track errorMessage = '';

    // Fetch country names for the combobox
    @wire(getCountryNames)
    wiredCountries({ error, data }) {
        if (data) {
            this.countryOptions = data.map(country => ({ label: country, value: country }));
        } else if (error) {
            this.errorMessage = 'Error loading countries';
        }
    }

    // Fetch current Account record to set default values
    @wire(getRecord, { recordId: '$recordId', fields: [COUNTRY_FIELD, REGION_FIELD] })
    wiredRecord({ error, data }) {
        if (data) {
            this.countryValue = data.fields.Country__c.value || '';
            this.regionValue = data.fields.Region2__c.value || '';
            
            // Fetch regions for the default country value
            this.fetchRegionsForCountry(this.countryValue);
        } else if (error) {
            this.errorMessage = 'Error loading record';
        }
    }

    handleCountryChange(event) {
        this.countryValue = event.detail.value;
        this.regionValue = ''; // Reset region value
        this.fetchRegionsForCountry(this.countryValue);
        this.saveRecord(); // Automatically save changes
    }

    handleRegionChange(event) {
        this.regionValue = event.detail.value;
        this.saveRecord(); // Automatically save changes
    }

    fetchRegionsForCountry(country) {
        if (country) {
            getRegionsForCountry({ countryName: country })
                .then(data => {
                    this.regionOptions = data.map(region => ({ label: region, value: region }));
                    // Validate if the current region is available in the new set
                    if (!this.regionOptions.some(option => option.value === this.regionValue)) {
                        this.regionValue = '';
                    }
                })
                .catch(error => {
                    this.errorMessage = 'Error loading regions';
                });
        } else {
            this.regionOptions = [];
        }
    }

    saveRecord() {
        const fields = {};
        fields[COUNTRY_FIELD.fieldApiName] = this.countryValue;
        fields[REGION_FIELD.fieldApiName] = this.regionValue;
        fields['Id'] = this.recordId;

        const recordInput = { fields };

        updateRecord(recordInput)
            .then(() => {
                this.dispatchEvent(
                    new ShowToastEvent({
                        title: 'Success',
                        message: 'Record updated successfully.',
                        variant: 'success',
                    }),
                );
            })
            .catch(error => {
                this.dispatchEvent(
                    new ShowToastEvent({
                        title: 'Error updating record',
                        message: error.body.message,
                        variant: 'error',
                    }),
                );
            });
    }
}