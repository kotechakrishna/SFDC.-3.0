import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import LightningConfirm from 'lightning/confirm';
import LightningPrompt from 'lightning/prompt';
import getMyPendingQuotes from '@salesforce/apex/PgpQuoteApprovalController.getMyPendingQuotes';
import decide from '@salesforce/apex/PgpQuoteApprovalController.decide';

const HOUR = 3600 * 1000;

/**
 * "Quotes Pending My Approval" (MOM items 16 and 17; redesigned 22-Oct-2026 for narrow Home columns):
 * one compact row per quote with its own Approve / Reject, plus bulk Approve / Reject of the
 * selected quotes with one comment. Only quotes assigned to the user (or their queues) are listed.
 */
export default class PgpPendingApprovals extends LightningElement {
    rows = [];
    selected = new Set();
    comments = '';
    error;
    busy = false;
    loaded = false;
    wired;

    @wire(getMyPendingQuotes)
    wiredItems(result) {
        this.wired = result;
        if (result.data) {
            const ids = new Set(result.data.map((r) => r.workItemId));
            this.selected = new Set([...this.selected].filter((id) => ids.has(id)));
            this.rows = result.data.map((r) => this.toRow(r));
            this.error = undefined;
            this.loaded = true;
        } else if (result.error) {
            this.error = result.error?.body?.message || 'Unable to load pending approvals.';
            this.rows = [];
            this.loaded = true;
        }
    }

    toRow(r) {
        const ageMs = r.submittedOn ? Date.now() - new Date(r.submittedOn).getTime() : 0;
        const hours = Math.floor(ageMs / HOUR);
        const waiting = hours < 1 ? 'just now' : hours < 24 ? `${hours}h` : `${Math.floor(hours / 24)}d`;
        const old = hours >= 48;
        const meta = [r.accountName, r.pricingMethod, r.lob].filter((x) => !!x).join(' · ');
        return {
            ...r,
            url: '/' + r.quoteId,
            isSelected: this.selected.has(r.workItemId),
            rowClass: this.selected.has(r.workItemId) ? 'row sel' : 'row',
            meta,
            revLabel: r.revision > 1 ? `Rev ${r.revision}` : null,
            total: r.totalText || '—',
            waitingLabel: `Waiting ${waiting}`,
            waitingClass: old ? 'age old' : 'age',
            submittedLabel: r.submittedBy ? `by ${r.submittedBy}` : ''
        };
    }

    refreshRows() {
        this.rows = this.rows.map((r) => ({
            ...r,
            isSelected: this.selected.has(r.workItemId),
            rowClass: this.selected.has(r.workItemId) ? 'row sel' : 'row'
        }));
    }

    // ---------------------------------------------------------------- getters

    get count() {
        return this.rows.length;
    }
    get title() {
        return `Quotes Pending My Approval (${this.count})`;
    }
    get hasRows() {
        return this.count > 0;
    }
    get isEmpty() {
        return this.loaded && !this.error && this.count === 0;
    }
    get selectedCount() {
        return this.selected.size;
    }
    get hasSelection() {
        return this.selected.size > 0;
    }
    get allSelected() {
        return this.count > 0 && this.selected.size === this.count;
    }
    get selectionText() {
        return `${this.selected.size} of ${this.count} selected`;
    }

    // ---------------------------------------------------------------- events

    handleSelect(event) {
        const id = event.target.dataset.id;
        if (event.target.checked) {
            this.selected.add(id);
        } else {
            this.selected.delete(id);
        }
        this.selected = new Set(this.selected);
        this.refreshRows();
    }

    handleSelectAll(event) {
        this.selected = event.target.checked ? new Set(this.rows.map((r) => r.workItemId)) : new Set();
        this.refreshRows();
    }

    handleComments(event) {
        this.comments = event.target.value || '';
    }

    handleRefresh() {
        return refreshApex(this.wired);
    }

    /** Approve one quote from its row. */
    async handleRowApprove(event) {
        const row = this.rows.find((r) => r.workItemId === event.currentTarget.dataset.id);
        const ok = await LightningConfirm.open({
            label: 'Approve quote',
            message: `Approve ${row.quoteName} (${row.quoteNumber}) – ${row.total}?`,
            theme: 'success'
        });
        if (ok) {
            await this.run([row.workItemId], 'Approve', '');
        }
    }

    /** Reject one quote from its row; asks for the rejection comment. */
    async handleRowReject(event) {
        const row = this.rows.find((r) => r.workItemId === event.currentTarget.dataset.id);
        const comment = await LightningPrompt.open({
            label: `Reject ${row.quoteNumber}`,
            message: `Why is ${row.quoteName} rejected? The comment is kept as the rejection remark.`,
            theme: 'warning'
        });
        if (comment === null || comment === undefined) {
            return;
        }
        if (!comment.trim()) {
            this.toast('Comment required', 'Enter a comment to reject.', 'warning');
            return;
        }
        await this.run([row.workItemId], 'Reject', comment.trim());
    }

    async handleBulkApprove() {
        const n = this.selected.size;
        const ok = await LightningConfirm.open({
            label: 'Approve selected',
            message: `Approve ${n} quote${n === 1 ? '' : 's'}?`,
            theme: 'success'
        });
        if (ok) {
            await this.run([...this.selected], 'Approve', this.comments.trim());
        }
    }

    async handleBulkReject() {
        if (!this.comments.trim()) {
            this.toast('Comment required', 'Enter a comment to reject - it is kept as the rejection remark.', 'warning');
            return;
        }
        const n = this.selected.size;
        const ok = await LightningConfirm.open({
            label: 'Reject selected',
            message: `Reject ${n} quote${n === 1 ? '' : 's'}?`,
            theme: 'warning'
        });
        if (ok) {
            await this.run([...this.selected], 'Reject', this.comments.trim());
        }
    }

    async run(workItemIds, action, comments) {
        this.busy = true;
        try {
            const result = await decide({ workItemIds, action, comments });
            if (result.succeeded) {
                const done = action === 'Approve' ? 'approved' : 'rejected';
                this.toast(`Quote${result.succeeded === 1 ? '' : 's'} ${done}`,
                    `${result.succeeded} quote${result.succeeded === 1 ? '' : 's'} ${done}.`, 'success');
            }
            if (result.errors && result.errors.length) {
                this.toast('Some quotes were not processed', result.errors.join('\n'), 'error');
            }
            workItemIds.forEach((id) => this.selected.delete(id));
            this.selected = new Set(this.selected);
            this.comments = '';
            await refreshApex(this.wired);
        } catch (e) {
            this.toast('Error', e?.body?.message || e.message, 'error');
        } finally {
            this.busy = false;
        }
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant, mode: variant === 'error' ? 'sticky' : 'dismissible' }));
    }
}