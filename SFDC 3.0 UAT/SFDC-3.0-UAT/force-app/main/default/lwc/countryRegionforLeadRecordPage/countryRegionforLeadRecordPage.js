import { LightningElement, track, wire, api } from 'lwc';
import { getRecord, updateRecord } from 'lightning/uiRecordApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getCountryNames from '@salesforce/apex/CountryMetadataController.getCountryNames';
import getRegionsForCountry from '@salesforce/apex/CountryMetadataController.getRegionsForCountry';
import getCountryName from '@salesforce/apex/CountryMetadataController.getCountryName';
import getRegionName from '@salesforce/apex/CountryMetadataController.getRegionName';
import getCountryAPI from '@salesforce/apex/CountryMetadataController.getCountryAPI';
import getRegionAPI from '@salesforce/apex/CountryMetadataController.getRegionAPI';

// Define the fields to retrieve and update from the Lead object
import COUNTRY_FIELD from '@salesforce/schema/Lead.Country__c';
import REGION_FIELD from '@salesforce/schema/Lead.Region2__c';

export default class CountryRegionforLeadRecordPage extends LightningElement {
    @api recordId; // Holds the record ID
    @track countryOptions = [];
    @track regionOptions = [];
    @track countryValue = ''; // country label, shown in the UI
    @track regionValue = ''; // region label, shown in the UI
    @track errorMessage = '';

    // Fetch country names for the combobox (labels, e.g. "India")
    @wire(getCountryNames)
    wiredCountries({ error, data }) {
        if (data) {
            this.countryOptions = data.map(country => ({ label: country, value: country }));
        } else if (error) {
            this.errorMessage = 'Error loading countries';
        }
    }

    // Fetch current Lead record to set default values.
    // Country__c/Region2__c store API codes (e.g. "IN"/"01"), so resolve them
    // back to display labels for the combobox.
    @wire(getRecord, { recordId: '$recordId', fields: [COUNTRY_FIELD, REGION_FIELD] })
    wiredRecord({ error, data }) {
        if (data) {
            const countryCode = data.fields.Country__c.value || '';
            const regionCode = data.fields.Region2__c.value || '';

            if (!countryCode) {
                return;
            }

            getCountryName({ CountryAPI: countryCode })
                .then(countryLabel => {
                    this.countryValue = countryLabel || '';
                    this.fetchRegionsForCountry(this.countryValue);
                    if (this.countryValue && regionCode) {
                        return getRegionName({ CountryAPI: countryCode, RegionAPI: regionCode });
                    }
                    return '';
                })
                .then(regionLabel => {
                    if (regionLabel) {
                        this.regionValue = regionLabel;
                    }
                })
                .catch(() => {
                    this.errorMessage = 'Error resolving country/region';
                });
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
        // Country__c/Region2__c must hold API codes, not display labels,
        // so translate the selected labels before writing to the record.
        Promise.all([
            getCountryAPI({ Country: this.countryValue, region: this.regionValue }),
            this.regionValue
                ? getRegionAPI({ Country: this.countryValue, region: this.regionValue })
                : Promise.resolve(''),
        ])
            .then(([countryCode, regionCode]) => {
                if (!countryCode) {
                    // No Country_Meta_Data__mdt match for the picked label - saving
                    // blank would silently fail Country__c's required/restricted
                    // picklist validation. Surface it instead of failing quietly.
                    throw new Error(
                        `Could not resolve "${this.countryValue}" to a country code. ` +
                        'Try reselecting the country (the list may have been stale).'
                    );
                }
                const fields = {};
                fields[COUNTRY_FIELD.fieldApiName] = countryCode;
                fields[REGION_FIELD.fieldApiName] = regionCode;
                fields['Id'] = this.recordId;

                return updateRecord({ fields });
            })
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
                        message: error.body ? error.body.message : error.message,
                        variant: 'error',
                    }),
                );
            });
    }
}