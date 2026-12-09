import { LightningElement, track, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CurrentPageReference } from 'lightning/navigation';
import { CloseActionScreenEvent } from 'lightning/actions'; 
import fetchQuotePrice from '@salesforce/apex/SAPIntegration.fetchQuotePrice';

export default class QuoteProcessor extends LightningElement {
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
            this.syncQuote();
        } //else {
            //this.showToast('Error', 'Record ID is not available.', 'error');
        //}
    }

    syncQuote() {
        console.log('Syncing Quote with SAP for recordId:', this.recordId);

        this.showSpinner = true; // Show spinner before calling Apex

        fetchQuotePrice({ quoteId: this.recordId })
            .then((result) => {
                console.log('Apex Response:', result);

                //this.resultData = JSON.stringify(result, null, 2); // Format response data for display
                this.resultData = result.message;
                this.errorMessage = ''; // Clear previous error messages
                this.showToast('Info', 'Quote sync Initiated.', 'info');
            })
            .catch((error) => {
                console.error('Error:', error);

                this.resultData = ''; // Clear previous response data
                
                this.errorMessage = error.body?.message || 'Failed to sync Quote with SAP.';
                this.showToast('Error', result.responseBody, 'error');
            })
            .finally(() => {
                this.showSpinner = false; // Hide spinner after the process completes
                console.log(
                        'Syncing Quote with SAP for recordId:',
                    this.recordId,
                    'is complete'
                );
                if(!(this.resultData.includes('Error') || this.resultData.includes('Failure'))){
                    setTimeout(() => {
                        this.dispatchEvent(new CloseActionScreenEvent());
                       setTimeout(() => {
                            window.location.reload();
                        }, 500);
                    }, 500);
                }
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