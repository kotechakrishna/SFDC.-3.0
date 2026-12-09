import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import getQuotationHtml from '@salesforce/apex/PgpPriceQuotationController.getQuotationHtml';
import generatePdfForQuote from '@salesforce/apex/PgpPriceQuotationController.generatePdfForQuote';

/*
 * The quotation document is built in Apex (PgpQuotationHtml, 19-Oct-2026) so the screen, the
 * saved PDF and the PDF attached to the approval email are the same document. This component
 * only shows that HTML and asks Apex to save it as a PDF.
 */
export default class PgpPriceQuotation extends LightningElement {
    @api gstRate = 18;

    html;
    error;
    isLoading = true;
    painted = false;
    _recordId;

    /*
     * Loaded imperatively (not a cacheable wire) so the quotation always reflects
     * the latest Configure Quote save - the action is usually opened right after it.
     * In a record action the id can arrive after connectedCallback, hence the setter.
     */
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

    load() {
        this.isLoading = true;
        getQuotationHtml({ quoteId: this._recordId, gstRate: this.gstRate })
            .then((html) => {
                this.html = html;
                this.error = undefined;
            })
            .catch((error) => {
                this.html = undefined;
                this.error = error.body ? error.body.message : error.message;
            })
            .finally(() => {
                this.isLoading = false;
                this.painted = false;
            });
    }

    /*
     * The sheet lives behind an if:true, so its container does not exist yet when
     * the data arrives - it first appears on the render that follows. Painting
     * here (once, guarded) is what catches it. Values are escaped in Apex.
     */
    renderedCallback() {
        if (this.painted || !this.html) {
            return;
        }
        const host = this.template.querySelector('[data-id="sheet"]');
        if (host) {
            host.innerHTML = this.html;
            this.painted = true;
        }
    }

    get hasError() {
        return !!this.error;
    }

    get isReady() {
        return !!this.html && !this.error;
    }

    handleSaveAsPdf() {
        if (!this.html) {
            return;
        }
        this.isLoading = true;
        generatePdfForQuote({ quoteId: this.recordId, gstRate: this.gstRate })
            .then((contentDocId) => {
                this.isLoading = false;
                window.open(`/sfc/servlet.shepherd/document/download/${contentDocId}`, '_blank');
                this.toast('Success', "PDF saved in the Quote's Files and downloaded", 'success');
                // When launched from the "Create Price Quotation" action, close the modal
                // now that the file is downloading (no-op on an embedded page).
                this.dispatchEvent(new CloseActionScreenEvent());
            })
            .catch((error) => {
                this.isLoading = false;
                const message = error.body ? error.body.message : error.message;
                this.toast('Error', `Failed to generate PDF: ${message}`, 'error');
            });
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}