import { LightningElement, api } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { RefreshEvent } from 'lightning/refresh';
import getOptions from '@salesforce/apex/PgpCustomerMoqController.getOptions';
import selectMoq from '@salesforce/apex/PgpCustomerMoqController.selectMoq';

/**
 * [NEW - Configure Quote] "Customer Selected MOQ" quick action: on a Customer Accepted,
 * MOQ-Based quote the user records which MOQ tier the customer chose.
 */
export default class PgpCustomerMoq extends LightningElement {
    @api recordId;
    options = [];
    selectedId;
    loading = true;
    saving = false;
    error;

    connectedCallback() {
        getOptions({ quoteId: this.recordId })
            .then((d) => {
                this.options = d;
                const sel = d.find((o) => o.selected);
                this.selectedId = sel ? sel.id : d.length ? d[0].id : undefined;
            })
            .catch((e) => {
                this.error = this.msg(e);
            })
            .finally(() => {
                this.loading = false;
            });
    }

    get radioOptions() {
        return this.options.map((o) => ({ label: (o.product ? o.product + ' — ' : '') + o.label, value: o.id }));
    }
    get hasOptions() {
        return this.options.length > 0;
    }

    handleChange(event) {
        this.selectedId = event.detail.value;
    }

    handleSave() {
        if (!this.selectedId) {
            return;
        }
        this.saving = true;
        selectMoq({ quoteId: this.recordId, pricingId: this.selectedId })
            .then(() => {
                this.toast('Saved', 'Customer-selected MOQ recorded.', 'success');
                this.dispatchEvent(new RefreshEvent());
                this.close();
            })
            .catch((e) => this.toast('Save failed', this.msg(e), 'error'))
            .finally(() => {
                this.saving = false;
            });
    }

    close() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }
    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
    msg(e) {
        return (e && e.body && e.body.message) || (e && e.message) || 'Unexpected error.';
    }
}