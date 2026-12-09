import { LightningElement, api } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getGroups from '@salesforce/apex/InvoiceEmailController.getGroups';
import send from '@salesforce/apex/InvoiceEmailController.send';

const COLUMNS = [
    { label: 'Invoice No', fieldName: 'invoiceNo' },
    { label: 'Invoice Date', fieldName: 'invoiceDate', type: 'date-local', typeAttributes: { day: '2-digit', month: 'short', year: 'numeric' } },
    { label: 'Due Date', fieldName: 'dueDate', type: 'date-local', typeAttributes: { day: '2-digit', month: 'short', year: 'numeric' } },
    { label: 'Amount', fieldName: 'amount', type: 'currency', typeAttributes: { currencyCode: { fieldName: 'currencyCode' } } },
    { label: 'Pending', fieldName: 'pending', type: 'currency', typeAttributes: { currencyCode: { fieldName: 'currencyCode' } } },
    { label: 'Days Overdue', fieldName: 'daysOverdue', type: 'number', initialWidth: 110 },
    { label: 'Last Emailed', fieldName: 'lastEmailed', wrapText: true }
];

export default class InvoiceEmailSender extends LightningElement {
    _recordId;
    columns = COLUMNS;
    groups = [];
    loading = false;
    error;

    // recordId arrives after construction in quick actions; load once it is set.
    @api
    get recordId() { return this._recordId; }
    set recordId(v) {
        const first = !this._recordId && v;
        this._recordId = v;
        if (first) this.load();
    }

    get isEmpty() { return !this.loading && !this.error && this.groups.length === 0; }

    async load() {
        this.loading = true;
        this.error = undefined;
        try {
            const data = await getGroups({ accountId: this._recordId });
            this.groups = data.map((g) => this.decorate(g));
        } catch (e) {
            this.error = this.msg(e);
        } finally {
            this.loading = false;
        }
    }

    decorate(g) {
        const isOpp = !!g.opportunityId;
        const cur = g.invoices.length ? g.invoices[0].currencyCode : '';
        const rows = g.invoices.map((i) => ({
            ...i,
            lastEmailed: i.lastEmailedOn
                ? `${i.lastEmailedTo || ''} · ${new Date(i.lastEmailedOn).toLocaleString()}`
                : ''
        }));
        const out = {
            ...g,
            isOpp,
            isNone: !isOpp,
            icon: isOpp ? 'standard:opportunity' : 'standard:account',
            rows,
            selected: rows.map((r) => r.id),
            totalLabel: `${cur} ${Number(g.totalPending || 0).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`,
            othersLabel: (g.others || []).map((p) => p.name + (p.role ? ` (${p.role})` : '')).join(', '),
            contactOptions: (g.accountContacts || []).map((p) => ({ label: `${p.name} <${p.email}>`, value: p.email })),
            boxes: (g.sources || []).map((src) => ({ field: src.field, value: src.value || '' })),
            pick: null,
            otherTo: '',
            otherCc: '',
            sending: false
        };
        return this.refresh(out);
    }

    // Recomputes what the template shows from the box values: the To/CC box lists, the joined To/CC and the Send state.
    refresh(g) {
        const view = (g.sources || []).map((src, idx) => ({
            idx,
            key: `${g.key}-${idx}`,
            field: src.field,
            label: src.label,
            value: g.boxes[idx].value,
            note: src.note,
            placeholder: 'Please enter email'
        }));
        const join = (field, other) =>
            [...g.boxes.filter((b) => b.field === field).map((b) => b.value), other].filter((v) => (v || '').trim()).join(', ');
        g.toBoxes = view.filter((v) => v.field === 'To');
        g.ccBoxes = view.filter((v) => v.field === 'CC');
        g.to = join('To', g.otherTo);
        g.cc = join('CC', g.otherCc);
        g.sendDisabled = g.sending || !g.selected.length || !g.to.trim();
        return g;
    }

    update(key, changes) {
        this.groups = this.groups.map((g) => (g.key !== key ? g : this.refresh({ ...g, ...changes })));
    }

    handleBox(e) {
        const key = e.target.dataset.key;
        const idx = Number(e.target.dataset.idx);
        const g = this.groups.find((x) => x.key === key);
        this.update(key, { boxes: g.boxes.map((b, i) => (i === idx ? { ...b, value: e.detail.value } : b)) });
    }

    handleSelect(e) {
        this.update(e.target.dataset.key, { selected: e.detail.selectedRows.map((r) => r.id) });
    }
    handleField(e) {
        this.update(e.target.dataset.key, { [e.target.dataset.field]: e.detail.value });
    }
    // No-Opportunity group: picking a contact appends its email to Other To (once).
    handlePick(e) {
        const key = e.target.dataset.key;
        const g = this.groups.find((x) => x.key === key);
        const email = e.detail.value;
        const list = (g.otherTo || '').split(/[,;\s]+/).filter((x) => x);
        if (!list.some((x) => x.toLowerCase() === email.toLowerCase())) list.push(email);
        this.update(key, { otherTo: list.join(', '), pick: null });
    }

    async handleSend(e) {
        const key = e.target.dataset.key;
        const g = this.groups.find((x) => x.key === key);
        this.update(key, { sending: true });
        try {
            const message = await send({
                accountId: this._recordId,
                opportunityId: g.opportunityId || null,
                invoiceIds: g.selected,
                toEmails: g.to,
                ccEmails: g.cc
            });
            this.dispatchEvent(new ShowToastEvent({ title: 'Email sent', message, variant: 'success' }));
            await this.load();
        } catch (err) {
            this.update(key, { sending: false });
            this.dispatchEvent(new ShowToastEvent({ title: 'Email not sent', message: this.msg(err), variant: 'error', mode: 'sticky' }));
        }
    }

    close() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    msg(e) {
        return (e && e.body && e.body.message) || (e && e.message) || 'Unexpected error';
    }
}