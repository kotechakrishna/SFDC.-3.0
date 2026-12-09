import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import { RefreshEvent } from 'lightning/refresh';
import getRecipients from '@salesforce/apex/QuoteSendToCustomerController.getRecipients';
import sendQuote from '@salesforce/apex/QuoteSendToCustomerController.sendQuote';
import getEmailPreview from '@salesforce/apex/QuoteSendToCustomerController.getEmailPreview';
import getQuotationHtml from '@salesforce/apex/PgpPriceQuotationController.getQuotationHtml';

/**
 * Send Quote To Customer quick action: shows From / To / Cc and the subject, lets the user preview
 * the email body and the attached Price Quotation, then emails the PDF from Salesforce to the
 * customer and the sales rep (LOB approvers in copy) and sets the status to "Presented to Customer".
 * Manual only - nothing is sent automatically on approval.
 */
export default class PgpSendQuote extends LightningElement {
    _recordId;
    info;
    emailHtml;
    quoteHtml;
    previewError;
    previewMode = '';       // '' | 'email' | 'pdf'
    paintedMode = '';
    loading = true;
    sending = false;
    errorMsg;

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        const changed = value !== this._recordId;
        this._recordId = value;
        if (changed && value) {
            this.load();
        }
    }

    async load() {
        this.loading = true;
        try {
            this.info = await getRecipients({ quoteId: this._recordId });
            if (this.info && this.info.canSend) {
                getEmailPreview({ quoteId: this._recordId })
                    .then((html) => { this.emailHtml = html; })
                    .catch((e) => { this.previewError = this.reduce(e); });
                getQuotationHtml({ quoteId: this._recordId, gstRate: 18 })
                    .then((html) => { this.quoteHtml = html; })
                    .catch(() => { /* quotation preview is optional */ });
            }
        } catch (e) {
            this.errorMsg = this.reduce(e);
        } finally {
            this.loading = false;
        }
    }

    renderedCallback() {
        if (!this.previewMode) {
            return;
        }
        const html = this.previewMode === 'email' ? this.emailHtml : this.quoteHtml;
        if (this.paintedMode === this.previewMode || !html) {
            return;
        }
        const host = this.template.querySelector('[data-id="preview"]');
        if (host) {
            host.innerHTML = html; // values are escaped in Apex
            this.paintedMode = this.previewMode;
        }
    }

    get hasInfo() { return !!this.info; }
    get canSend() { return this.info && this.info.canSend && !this.sending; }
    get canSendDisabled() { return !this.canSend; }
    get sendLabel() { return this.sending ? 'Sending…' : 'Send to Customer'; }

    get showEmail() { return this.previewMode === 'email'; }
    get showPdf() { return this.previewMode === 'pdf'; }
    get emailBtnVariant() { return this.previewMode === 'email' ? 'brand' : 'neutral'; }
    get pdfBtnVariant() { return this.previewMode === 'pdf' ? 'brand' : 'neutral'; }

    showEmailPreview() { this.setMode('email'); }
    showPdfPreview() { this.setMode('pdf'); }
    setMode(mode) {
        this.previewMode = this.previewMode === mode ? '' : mode;
        this.paintedMode = '';
    }

    async handleSend() {
        this.sending = true;
        try {
            const msg = await sendQuote({ quoteId: this._recordId });
            this.toast('Quote sent', msg, 'success');
            this.dispatchEvent(new RefreshEvent());
            this.dispatchEvent(new CloseActionScreenEvent());
        } catch (e) {
            this.toast('Could not send', this.reduce(e), 'error');
            this.sending = false;
        }
    }

    handleCancel() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    reduce(e) {
        return (e && e.body && e.body.message) || (e && e.message) || 'Unexpected error.';
    }
}