import { api } from 'lwc';
import LightningModal from 'lightning/modal';
import getApprovalEmailPreview from '@salesforce/apex/ConfigureQuoteController.getApprovalEmailPreview';

/**
 * Submit Quote dialog (21-Oct-2026; approvers from the matrix 28-Oct-2026; sequential chain + email
 * preview 02-Nov-2026): shows the approver chain (LOB Approver 1 -> 2 -> 3 from the User Matrix) and
 * a preview of the approval request email. Approval is sequential - each approver is emailed only
 * after the previous one approves; blank approvers are skipped. Returns { action: 'submit' } or
 * { action: 'later' } (save only, quote stays Draft).
 */
export default class PgpSubmitApprovalModal extends LightningModal {
    @api quoteName;
    @api recordId;
    /** QuoteApproverService.Approvers */
    @api approvers;

    emailHtml;
    previewError;
    showPreview = false;
    painted = false;

    connectedCallback() {
        if (this.recordId) {
            getApprovalEmailPreview({ quoteId: this.recordId })
                .then((html) => { this.emailHtml = html; })
                .catch((e) => { this.previewError = (e && e.body && e.body.message) || 'preview unavailable'; });
        }
    }

    renderedCallback() {
        if (this.painted || !this.showPreview || !this.emailHtml) {
            return;
        }
        const host = this.template.querySelector('[data-id="approval-preview"]');
        if (host) {
            host.innerHTML = this.emailHtml; // values are escaped in Apex
            this.painted = true;
        }
    }

    get found() {
        return this.approvers && this.approvers.found;
    }
    get approverList() {
        const a = this.approvers || {};
        return [a.approver1Name, a.approver2Name, a.approver3Name]
            .filter((n) => !!n)
            .map((name, i) => ({ key: String(i), step: i + 1, name }));
    }
    get basis() {
        const a = this.approvers || {};
        return `From the approver matrix: LOB ${a.lob || '-'}, country ${a.country || '-'}${a.matrixRow ? ` (${a.matrixRow})` : ''}.`;
    }
    get message() {
        return this.approvers ? this.approvers.message : 'The approvers could not be loaded.';
    }
    get submitDisabled() {
        return !this.found;
    }
    get hasPreview() {
        return !!this.emailHtml;
    }
    get previewLabel() {
        return this.showPreview ? 'Hide approval email' : 'Show approval email';
    }

    togglePreview() {
        this.showPreview = !this.showPreview;
        this.painted = false;
    }

    handleCancel() {
        this.close(null);
    }

    handleLater() {
        this.close({ action: 'later' });
    }

    handleSubmit() {
        this.close({ action: 'submit' });
    }
}