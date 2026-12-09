import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { CloseActionScreenEvent } from 'lightning/actions';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getRevisionInfo from '@salesforce/apex/QuoteRevisionService.getRevisionInfo';
import createRevision from '@salesforce/apex/QuoteRevisionService.createRevision';

/**
 * Quote action "Create Revision" (Final Design Quote, 19-Oct-2026): the customer asked for a
 * material change on a presented quote, so the quote is closed as Customer Denied - Negotiation
 * and a new revision with all lines and prices is created and synced.
 */
export default class PgpCreateRevision extends NavigationMixin(LightningElement) {
    _recordId;
    info;
    error;
    request = '';
    busy = false;

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        const changed = value && value !== this._recordId;
        this._recordId = value;
        if (changed) {
            this.load();
        }
    }

    async load() {
        this.busy = true;
        try {
            this.info = await getRevisionInfo({ quoteId: this._recordId });
            this.error = undefined;
        } catch (e) {
            this.error = e?.body?.message || e.message;
        } finally {
            this.busy = false;
        }
    }

    get loaded() {
        return !!this.info;
    }
    get eligible() {
        return this.info && this.info.eligible;
    }
    get createDisabled() {
        return this.busy || !this.eligible || !this.request.trim();
    }

    handleRequest(event) {
        this.request = event.target.value || '';
    }

    handleCancel() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    async handleCreate() {
        this.busy = true;
        try {
            const newId = await createRevision({ quoteId: this._recordId, customerRequest: this.request.trim() });
            this.dispatchEvent(new ShowToastEvent({
                title: 'Revision created',
                message: `${this.info.nextName} created with all lines and prices. It becomes the active revision in a few seconds and must be approved before it is sent to the customer.`,
                variant: 'success'
            }));
            this.dispatchEvent(new CloseActionScreenEvent());
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: { recordId: newId, objectApiName: 'Quote', actionName: 'view' }
            });
        } catch (e) {
            this.error = e?.body?.message || e.message;
        } finally {
            this.busy = false;
        }
    }
}