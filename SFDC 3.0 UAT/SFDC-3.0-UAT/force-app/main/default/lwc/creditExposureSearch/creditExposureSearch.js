import { LightningElement, api } from 'lwc';

import getCreditExposure from '@salesforce/apex/CreditExposureSearchController.getCreditExposure';

// Datatable columns - Customer Code and Credit Segment come from Salesforce, Credit Exposure from SAP
const COLUMNS = [
    { label: 'Customer Code', fieldName: 'customerCode', type: 'text', wrapText: true },
    { label: 'Credit Segment', fieldName: 'creditSegment', type: 'text', wrapText: true },
    {
        label: 'Credit Exposure',
        fieldName: 'creditExposure',
        type: 'number',
        typeAttributes: { minimumFractionDigits: 2, maximumFractionDigits: 2 },
        cellAttributes: { alignment: 'left' }
    }
];

export default class CreditExposureSearch extends LightningElement {
    // Public properties set by record page
    @api recordId;
    @api objectApiName;

    // Component state variables
    isLoading = false;
    hasSearched = false;
    exposureData = [];
    errorMessage = ''; // Inline error message displayed in the component

    get columns() { return COLUMNS; }
    get hasResult() { return this.exposureData.length > 0; }
    get hasError() { return !!this.errorMessage; }
    get cardTitle() { return 'Credit Exposure'; }
    get cardIcon() { return 'standard:currency'; }

    // Show no-results message only after a search, when not loading, no error, and no data
    get showNoResults() { return this.hasSearched && !this.hasResult && !this.isLoading && !this.hasError; }

    // Lifecycle - auto-fetch credit exposure on record page
    connectedCallback() {
        this._fetchCreditExposure();
    }

    // Event handler - refresh button click
    handleRefresh() {
        this._fetchCreditExposure();
    }

    // Fetch credit exposure from SAP for the current Credit Management Detail record
    _fetchCreditExposure() {
        if (!this.recordId) { return; }
        this.isLoading = true;
        this.hasSearched = true;
        this.errorMessage = '';
        this.exposureData = [];
        getCreditExposure({ recordId: this.recordId })
            .then(result => {
                if (result.statusCode !== 200) {
                    this.errorMessage = result.message ?? 'Failed to fetch credit exposure.';
                    return;
                }
                // CPI returns { "root": { "Credit_Exposure": ... } } (flat shape also accepted);
                // the request payload holds the Salesforce values sent to SAP
                const body = JSON.parse(result.responseBody);
                const exposure = (body?.root ?? body)?.Credit_Exposure;
                if (exposure === undefined || exposure === null || exposure === '') { return; }
                const request = JSON.parse(result.payload);
                this.exposureData = [{
                    id: this.recordId,
                    customerCode: request.Customer_Code,
                    creditSegment: request.Credit_Segment,
                    // Strip thousands separators so "1,234.50" displays as a number
                    creditExposure: Number(String(exposure).replace(/,/g, ''))
                }];
            })
            .catch(error => { this.errorMessage = error.body?.message ?? 'Failed to fetch credit exposure.'; })
            .finally(() => { this.isLoading = false; });
    }
}