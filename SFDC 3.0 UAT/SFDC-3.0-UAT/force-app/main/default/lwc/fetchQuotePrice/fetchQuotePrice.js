import { LightningElement, api } from 'lwc';
// Live SAP material-pricing fetch (new integration). The old QuotePriceController stub is kept as backup.
import fetchMaterialPricing
    from '@salesforce/apex/MaterialPricingService.fetchMaterialPricing';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

export default class FetchQuotePrice extends LightningElement {
    @api recordId; // Quote Id
    isLoading = false;

    handleClick() {
        this.isLoading = true;

        fetchMaterialPricing({ quoteId: this.recordId })
            .then((message) => {
                this.dispatchEvent(
                    new ShowToastEvent({
                        title: 'SAP prices fetched',
                        message: message || 'Quote line prices updated.',
                        variant: 'success'
                    })
                );
            })
            .catch(error => {
                this.dispatchEvent(
                    new ShowToastEvent({
                        title: 'Error',
                        message: error.body.message,
                        variant: 'error'
                    })
                );
            })
            .finally(() => {
                this.isLoading = false;
            });
    }
}