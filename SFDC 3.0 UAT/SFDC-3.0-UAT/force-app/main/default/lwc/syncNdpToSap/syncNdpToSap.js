import { LightningElement, track, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CurrentPageReference } from 'lightning/navigation';
import postNpdToSap from '@salesforce/apex/SAPIntegration.postNpdToSap';

export default class SyncNdpToSap extends LightningElement {
    @track recordId = ''; // Holds the record ID passed from the page
    @track showSpinner = false; // Controls spinner visibility
    @track resultData = ''; // Stores the response data from Apex
    @track errorMessage = ''; // Stores error messages, if any

    @wire(CurrentPageReference)
    pageRef;

    connectedCallback() {
        // Get the record ID from the page reference state
        this.recordId = this.pageRef?.state?.recordId || '';
        console.log('Connected Callback - recordId:', this.recordId);

        // Validate the record ID and start the sync process
        if (this.recordId) {
            this.syncOpportunity();
        }
    }

    syncOpportunity() {
        this.showSpinner = true; // Show spinner before calling Apex

        postNpdToSap({ opportunityId: this.recordId })
            .then((result) => {
                console.log('Apex Response:', result);

                if (result.statusCode === 400) {
                    this.errorMessage = result.responseBody;
                    this.showToast('Error', this.errorMessage, 'error');
                } else {
                    this.resultData = 'Opportunity sync Initiated.'; // Format response data for display
                    this.errorMessage = ''; // Clear previous error messages
                    this.showToast('Info', 'Opportunity sync Initiated.', 'info');
                }
            })
            .catch((error) => {
                console.error('Error:', error);

                this.resultData = ''; // Clear previous response data
                this.errorMessage = error.body?.message || 'Failed to sync opportunity with SAP.';
                this.showToast('Error', this.errorMessage, 'error');
            })
            .finally(() => {
                this.showSpinner = false; // Hide spinner after the process completes
            });
    }

    showToast(title, message, variant) {
        const event = new ShowToastEvent({
            title: title,
            message: message,
            variant: variant,
        });
        this.dispatchEvent(event);
    }
}