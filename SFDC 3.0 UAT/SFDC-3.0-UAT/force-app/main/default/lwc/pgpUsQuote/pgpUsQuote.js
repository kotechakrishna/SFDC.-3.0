import { LightningElement, api, wire, track } from 'lwc';
import { CurrentPageReference, NavigationMixin } from 'lightning/navigation';
import { getRecord, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import LightningConfirm from 'lightning/confirm';
import submitForApproval from '@salesforce/apex/ConfigureQuoteController.submitForApproval';
import saveUsQuote from '@salesforce/apex/PgpUsQuoteController.saveUsQuote';
import getUsMoq from '@salesforce/apex/PgpUsQuoteController.getUsMoq';
import getUsContext from '@salesforce/apex/PgpUsQuoteController.getUsContext';
import getPriorQuotes from '@salesforce/apex/PgpUsQuoteController.getPriorQuotes';
import getUsLookups from '@salesforce/apex/PgpUsQuoteController.getUsLookups';
import getUsPicklists from '@salesforce/apex/PgpUsQuoteController.getUsPicklists';
import ensureHeaderDefaults from '@salesforce/apex/PgpUsQuoteController.ensureHeaderDefaults';
import getAqlStatus from '@salesforce/apex/PgpUsQuoteController.getAqlStatus';
import attachCustomerAqlFile from '@salesforce/apex/PgpUsQuoteController.attachCustomerAqlFile';
import hasSegmentHead from '@salesforce/customPermission/US_Quote_Segment_Head';
import { US_SECTIONS, US_LAYOUT, US_QUOTE_FIELDS, US_REGIONS, US_LINE_SAVABLE } from 'c/pgpUsQuoteSchema';

/** Display fallbacks for the two lookup rows (used when the option list has not loaded). */
const LOOKUP_NAME_PATH = { contact: 'Contact.Name', priorQuote: 'Previous_Quote__r.QuoteNumber' };
/** Rows whose options come from PgpUsQuoteController.getUsLookups (BA review #14), not an org picklist. */
const LOOKUP_OPTIONS = { contact: 'contacts', priorQuote: 'priorQuotes' };
/** Always-readable field: the record loads even if the rep lacks access to some screen fields. */
const REQUIRED_FIELDS = ['Quote.Name'];
/**
 * 04-Dec-2026 UAT: every screen field is optional, so one field without access no longer blanks the
 * whole screen - the missing field shows an inline "No access" note instead.
 */
const FIELDS = Array.from(
    new Set([
        ...US_QUOTE_FIELDS,
        'Quote.Region__c',
        'Quote.GrandTotal',
        'Quote.OpportunityId',
        'Quote.Status',
        'Quote.Account.Name',
        ...Object.values(LOOKUP_NAME_PATH).map((p) => `Quote.${p}`)
    ])
);
const US_REGION_SET = new Set(US_REGIONS);
/** BA review #13.6: the screen edits a quote only in these statuses (same set as the controller). */
const EDITABLE_STATUSES = new Set(['Draft', 'Approval required', 'Costing Pricing Rejected']);
const BY_KEY = Object.fromEntries(US_SECTIONS.map((s) => [s.key, s]));
const ALL_ROWS = US_SECTIONS.flatMap((s) => s.rows || []);
const ROW_BY_KEY = Object.fromEntries(ALL_ROWS.map((row) => [row.key, row]));
/** Quote formula fields are read-only — never try to save them. */
const FORMULA_PATHS = new Set(['Account_Ship_to_Address__c', 'Sold_to__c', 'CSR__c', 'Division__c']);
/** Editable Quote-level rows whose field can actually be written -> { key: path }. */
const SAVABLE = Object.fromEntries(
    ALL_ROWS
        .filter((row) => row.scope === 'quote' && row.path && !row.create && row.control !== 'read' && row.control !== 'calc' && !FORMULA_PATHS.has(row.path))
        .map((row) => [row.key, row.path])
);
/** Reverse map (quote field path -> row key) so calcs can read live-edited quote values. */
const QUOTE_PATH_KEY = Object.fromEntries(Object.entries(SAVABLE).map(([k, p]) => [p, k]));
/** Line rows that carry a numeric value (coerce to Number before save / calc). */
const LINE_NUMERIC = new Set(
    ALL_ROWS.filter((row) => row.scope === 'line' && (row.fmt === 'number' || row.fmt === 'currency')).map((row) => row.path)
);
/** Empty inputs show a dash; wireframe tokens like '[plant]' are never shown to the rep. */
const cleanPh = (ph) => (ph && ph.indexOf('[') === -1 ? ph : '—');
/** Scopes loaded by getUsContext - when that call fails, their cells show an inline error. */
const CTX_SCOPES = new Set(['line', 'product', 'competitor']);

/**
 * [NEW - Configure Quote][USA] US / Canada quote screen.
 *
 * Full page at /lightning/cmp/c__pgpUsQuote?c__recordId=<QuoteId>, opened by the Quote
 * "Configure Quote" action on US/Canada quotes. Quote fields load via uiRecordApi;
 * line / product / competitor data and the MOQ tiers load via PgpUsQuoteController.
 *
 * BA review 04-Dec-2026: save-then-submit, unsaved-changes guard, read-only once approved/sent,
 * no invented MOQ tiers, MOQ rounded UP to whole pallets, contact / prior-quote / price-valid-from
 * pickers, conditional tariff fields, India-style label|value boxes. India screens untouched.
 */
export default class PgpUsQuote extends NavigationMixin(LightningElement) {
    _recordId;
    _initFor;
    _dirty = false; // BA review #13.2: unsaved user edits (auto-defaults are stored server-side, not counted)
    @track record;
    @track draft = {}; // edited Quote fields, keyed by row.key
    @track lineDraft = {}; // edited line fields, keyed by field API name
    @track ctx = { line: {}, product: {}, competitor: {} };
    @track tiers = [];
    @track priorQuotes = [];
    @track picklists = {};
    @track lookups = { contacts: [], priorQuotes: [], competitors: [] };
    @track aql = {};
    lookupError; // inline error on the contact / prior-quote / competitor pickers
    ctxError; // inline per-field load error for line / product / competitor cells
    // competitor (04-Dec-2026 UAT): picked / new competitor waits for the main Save
    competitorDraft; // Opportunity_Competitor__c id picked from the list
    @track newComp = { open: false, masterId: null, origin: '' };
    // PDF preview / Send (04-Dec-2026 UAT)
    showPreview = false;
    showSend = false;
    tiersLoaded = false;
    tiersError;
    isSaving = false;
    isSubmitting = false;
    error;

    @wire(getUsPicklists)
    wiredPicklists({ data }) {
        if (data) {
            this.picklists = data;
        }
    }

    // ------------------------------------------------------------ lifecycle

    connectedCallback() {
        // BA review #13.2: warn on refresh / tab close while there are unsaved edits
        this._onUnload = (e) => {
            if (this._dirty) {
                e.preventDefault();
                e.returnValue = '';
            }
        };
        window.addEventListener('beforeunload', this._onUnload);
        // the embedded Preview / Send components close themselves with the quick-action close event
        this.template.addEventListener('lightning__actionsclosescreen', () => this.closeModals());
    }

    disconnectedCallback() {
        window.removeEventListener('beforeunload', this._onUnload);
    }

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        this.init(value);
    }

    @wire(CurrentPageReference)
    wiredPageRef(pageRef) {
        this.init(pageRef && pageRef.state && pageRef.state.c__recordId);
    }

    @wire(getRecord, { recordId: '$_recordId', fields: REQUIRED_FIELDS, optionalFields: FIELDS })
    wiredQuote({ data, error }) {
        if (data) {
            this.record = data;
            this.error = undefined;
        } else if (error) {
            this.error = error;
        }
    }

    /**
     * Opens a quote once: the server first stores any blank defaults (header + material line), then the
     * screen loads context, MOQ tiers, lookup options and AQL status - so what is shown is what is stored.
     */
    init(id) {
        if (!id || this._initFor === id) {
            return;
        }
        this._initFor = id;
        this._recordId = id;
        this.tiersLoaded = false;
        ensureHeaderDefaults({ quoteId: id })
            .then((set) => (set && Object.keys(set).length ? notifyRecordUpdateAvailable([{ recordId: id }]) : null))
            .catch(() => {
                /* defaults are best-effort */
            })
            .finally(() => {
                this.loadContext();
                this.loadTiers();
                this.loadLookups();
                this.loadAql();
            });
    }

    // ------------------------------------------------------------ status / lock (BA review #13.6)

    get rawStatus() {
        return this.readPath('Status');
    }
    get isLocked() {
        return !!this.record && !EDITABLE_STATUSES.has(this.rawStatus);
    }
    get canEdit() {
        return !!this.record && !this.isLocked;
    }
    get lockMessage() {
        return `This quote is ${this.status} and is read-only. Create a revision to change prices or terms.`;
    }
    get actionsDisabled() {
        return !this.canEdit || !this.tiersLoaded || this.isSaving || this.isSubmitting;
    }
    get saveLabel() {
        return this.isSaving ? 'Saving…' : 'Save draft and finish';
    }
    get submitLabel() {
        return this.isSubmitting ? 'Submitting…' : 'Save and submit for approval';
    }
    get showDirty() {
        return this._dirty && this.canEdit;
    }

    // ------------------------------------------------------------ actions

    navigateToRecord() {
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: this._recordId, objectApiName: 'Quote', actionName: 'view' }
        });
    }

    /** BA review #13.2: Back asks before discarding unsaved edits. */
    async handleBack() {
        if (this._dirty) {
            const leave = await LightningConfirm.open({
                label: 'Unsaved changes',
                message: 'You have unsaved changes on this quote. Leave without saving them?',
                theme: 'warning',
                variant: 'header'
            });
            if (!leave) {
                return;
            }
        }
        this._dirty = false;
        this.navigateToRecord();
    }

    /** BA review #10: "Save draft and finish" - saves everything, then returns to the quote. */
    handleSaveFinish() {
        this.isSaving = true;
        this.doSave(false)
            .then((msg) => {
                this.toast('Draft saved', msg, 'success');
                this.navigateToRecord();
            })
            .catch((e) => this.toast('Save failed', this.errMsg(e), 'error'))
            .finally(() => {
                this.isSaving = false;
            });
    }

    /**
     * BA review #10 / #13.1: "Save and submit for approval" - always saves first (so the approver sees the
     * numbers on screen), then attaches the Customer AQL file when needed, then submits.
     */
    handleSaveSubmit() {
        this.isSubmitting = true;
        this.doSave(true)
            .then(() =>
                attachCustomerAqlFile({ quoteId: this._recordId })
                    .then((m) => {
                        if (m) {
                            this.toast('AQL document', m, 'info');
                        }
                    })
                    .catch(() => {
                        /* best-effort; never blocks submission */
                    })
            )
            .then(() => submitForApproval({ quoteId: this._recordId }))
            .then((status) => {
                this.toast('Submitted for approval', `Quote saved and submitted — status is now “${this.statusLabel(status)}”.`, 'success');
                return notifyRecordUpdateAvailable([{ recordId: this._recordId }]);
            })
            .catch((e) => this.toast('Could not save and submit', this.errMsg(e), 'error'))
            .finally(() => {
                this.isSubmitting = false;
            });
    }

    /** Saves header, line and MOQ tiers in one call. Rejects (nothing sent) when the tier grid is unsafe. */
    doSave(forSubmit) {
        if (this.tiersError) {
            return Promise.reject(new Error(this.tiersError));
        }
        if (this.newComp.open && !this.newComp.masterId && String(this.newComp.origin || '').trim()) {
            return Promise.reject(new Error('Pick the competitor company for the new competitor, or cancel it.'));
        }
        const problem = this.validateTiers(forSubmit);
        if (problem) {
            return Promise.reject(new Error(problem));
        }
        const { headerFields, lineFields, tiers } = this.collectSave();
        return saveUsQuote({ quoteId: this._recordId, headerFields, tiers, lineFields }).then((msg) => {
            this._dirty = false;
            this.draft = {};
            this.lineDraft = {};
            this.competitorDraft = undefined;
            this.newComp = { open: false, masterId: null, origin: '' };
            this.loadContext();
            this.loadTiers();
            this.loadLookups();
            this.loadAql();
            return notifyRecordUpdateAvailable([{ recordId: this._recordId }]).then(() => msg);
        });
    }

    /** Builds the save payload from the drafts and the MOQ grid. */
    collectSave() {
        // 1) editable Quote header fields the user changed
        const headerFields = {};
        Object.keys(this.draft).forEach((key) => {
            const path = SAVABLE[key];
            if (!path) {
                return;
            }
            const row = ROW_BY_KEY[key];
            let value = this.draft[key];
            if (row && row.dtype === 'checkbox') {
                value = ['true', 'yes', '1', 'y', 'checked'].includes(String(value).trim().toLowerCase());
            } else if (row && (row.fmt === 'currency' || row.fmt === 'number')) {
                value = this.toNum(value);
            } else if (value === '') {
                value = null; // cleared picklist / lookup
            }
            headerFields[path] = value;
        });

        // 1b) competitor (saved with the main Save): a new one wins over a pick from the list
        if (this.newComp.open && this.newComp.masterId) {
            headerFields._newCompetitorMasterId = this.newComp.masterId;
            headerFields._newCompetitorOrigin = this.newComp.origin || null;
        } else if (this.competitorDraft !== undefined) {
            headerFields.Competitor__c = this.competitorDraft || null;
        }

        // 2) editable line fields (keyed by field API name)
        const lineFields = {};
        Object.keys(this.lineDraft).forEach((path) => {
            if (!Object.values(US_LINE_SAVABLE).includes(path)) {
                return;
            }
            const value = this.lineDraft[path];
            lineFields[path] = LINE_NUMERIC.has(path) ? this.toNum(value) : value === '' ? null : value;
        });

        // UFRS-22: keep Tariff_Percentage__c (the PDF's source of truth) and Tariff_Value_Per_M__c in sync
        // with the entry mode, using the first tier's glass price as the reference.
        const ref = this._firstQuoted;
        if (ref > 0) {
            if (this._tariffMode === 'Value') {
                const val = this.numOf(this.lineVal('Tariff_Value_Per_M__c'));
                if (val > 0) {
                    lineFields.Tariff_Percentage__c = Number(((val / ref) * 100).toFixed(4));
                }
            } else {
                const pct = this.numOf(this.lineVal('Tariff_Percentage__c'));
                if (pct > 0) {
                    lineFields.Tariff_Value_Per_M__c = Number(((ref * pct) / 100).toFixed(2));
                }
            }
        }

        // 3) MOQ grid tiers - fully blank rows are left out
        const tiers = this.tiers.filter((t) => !this.isBlankTier(t)).map((t) => ({ moq: t.moq, quoted: t.quoted }));
        return { headerFields, lineFields, tiers };
    }

    isBlankTier(t) {
        return !String(t.moq || '').trim() && !String(t.quoted || '').trim();
    }

    /** MOQ grid checks - every used row needs a quantity; on submit also a price and at least one tier. */
    validateTiers(forSubmit) {
        const rows = this.tiers
            .map((t, i) => ({ n: i + 1, blank: this.isBlankTier(t), moq: this.numOf(t.moq), price: this.numOf(t.quoted) }))
            .filter((r) => !r.blank);
        for (const r of rows) {
            if (r.moq <= 0) {
                return `Enter the MOQ quantity for tier T${r.n} (or clear the row).`;
            }
            if (forSubmit && r.price <= 0) {
                return `Enter a price for tier T${r.n} before submitting.`;
            }
        }
        if (forSubmit && !rows.length) {
            return 'Add at least one MOQ tier with a price before submitting.';
        }
        return null;
    }

    /** Coerce a displayed string like "$1,625.00" / "12,000" to a Number (blank -> null, not 0). */
    toNum(value) {
        if (value === null || value === undefined || String(value).trim() === '') {
            return null;
        }
        const n = Number(String(value).replace(/[^0-9.-]/g, ''));
        return isNaN(n) ? null : n;
    }

    /** The product's pallet/pack packing (the US screen quotes one material, so take the one entry). */
    linePacking() {
        const vals = this.ctx && this.ctx.packing ? Object.values(this.ctx.packing) : [];
        return vals.length ? vals[0] : null;
    }

    /** Pallet dropdown options (code + label) from the Unit of Measure rows. */
    get palletOptions() {
        const pk = this.linePacking();
        return pk && pk.pallets ? pk.pallets.map((p) => ({ value: p.code, label: p.label })) : [];
    }

    /** The pallet row matching the line's selected Pallet_UOM__c (draft or saved), or null. */
    get selectedUsPallet() {
        const pk = this.linePacking();
        if (!pk || !pk.pallets) {
            return null;
        }
        const code = this.lineVal('Pallet_UOM__c');
        return pk.pallets.find((p) => p.code === code) || null;
    }

    /** Convert a dimension to inches by its unit; 1 decimal. */
    toInches(value, unit) {
        if (value === null || value === undefined) {
            return null;
        }
        const u = String(unit || '').toUpperCase();
        let inches = value;
        if (u === 'MM') {
            inches = value / 25.4;
        } else if (u === 'CM') {
            inches = value / 2.54;
        } else if (u === 'M') {
            inches = value * 39.3701;
        } else if (u === 'FT') {
            inches = value * 12;
        }
        return Math.round(inches * 10) / 10;
    }

    // ------------------------------------------------------------ loaders

    /**
     * BA review #13.3/#13.4: loads saved MOQ tiers. A quote with none opens with ONE blank row (grey hints,
     * no invented quantities). If loading fails, the grid stays empty and saving is disabled, so a save can
     * never replace the real tiers.
     */
    loadTiers() {
        if (!this._recordId) {
            return;
        }
        this.tiersError = undefined;
        getUsMoq({ quoteId: this._recordId })
            .then((rows) => {
                this.tiers =
                    rows && rows.length
                        ? rows.map((r, i) => ({ uid: `t${i}`, moq: this.fmtIntText(r.moq), quoted: r.quoted }))
                        : [this.blankTier()];
                this.tiersLoaded = true;
            })
            .catch((e) => {
                this.tiers = [];
                this.tiersLoaded = false;
                this.tiersError = `The saved MOQ tiers could not be loaded (${this.errMsg(e)}). Saving is disabled so they are not overwritten — reload the page.`;
            });
    }

    blankTier() {
        this._seq = (this._seq || 0) + 1;
        return { uid: `n${this._seq}`, moq: '', quoted: '' };
    }

    /** Loads line / product / competitor context for the calculations (keeps unsaved line edits). */
    loadContext() {
        if (!this._recordId) {
            return;
        }
        getUsContext({ quoteId: this._recordId })
            .then((data) => {
                this.ctxError = undefined;
                if (data) {
                    this.ctx = {
                        line: data.line || {},
                        product: data.product || {},
                        competitor: data.competitor || {},
                        packing: data.packing || {}
                    };
                }
            })
            .catch((e) => {
                // shown inline on each affected field (04-Dec-2026 UAT)
                this.ctxError = `Couldn't load: ${this.errMsg(e)}`;
            });
        this.loadPrior();
    }

    /** BA review #14: contact-role contacts + the account's other quotes for the two pickers. */
    loadLookups() {
        if (!this._recordId) {
            return;
        }
        getUsLookups({ quoteId: this._recordId })
            .then((d) => {
                this.lookups = {
                    contacts: (d && d.contacts) || [],
                    priorQuotes: (d && d.priorQuotes) || [],
                    competitors: (d && d.competitors) || []
                };
                this.lookupError = undefined;
            })
            .catch((e) => {
                this.lookups = { contacts: [], priorQuotes: [], competitors: [] };
                this.lookupError = `Couldn't load options: ${this.errMsg(e)}`;
            });
    }

    /** UFRS-37: previous quotes/prices for the same material & customer. */
    loadPrior() {
        getPriorQuotes({ quoteId: this._recordId })
            .then((data) => {
                const q = (data && data.quotes) || [];
                this.priorQuotes = q.map((r, i) => ({
                    uid: `pq${i}`,
                    quoteNo: r.quoteNo,
                    url: r.id ? `/lightning/r/Quote/${r.id}/view` : null,
                    date: r.date ? new Date(r.date).toLocaleDateString() : '—',
                    status: this.statusLabel(r.status),
                    moq: r.moq != null ? this.fmtNum(Number(r.moq)) : '—',
                    priceM: r.priceM != null ? `$ ${this.fmtMoney(Number(r.priceM))}` : '—'
                }));
            })
            .catch(() => {
                this.priorQuotes = [];
            });
    }

    get hasPriorQuotes() {
        return this.priorQuotes.length > 0;
    }
    get hasPrior() {
        return this.hasPriorQuotes;
    }

    /** UFRS-24: AQL document status for the banner (is a Customer AQL file required, and present). */
    loadAql() {
        if (!this._recordId) {
            return;
        }
        getAqlStatus({ quoteId: this._recordId })
            .then((s) => {
                this.aql = s || {};
            })
            .catch(() => {
                this.aql = {};
            });
    }

    get aqlWarn() {
        return this.aql && this.aql.required === true && this.aql.hasFile !== true;
    }
    get aqlHasFile() {
        return this.aql && this.aql.hasFile === true && !!this.aql.fileId;
    }
    get aqlFileLabel() {
        return this.aql && this.aql.fileTitle ? `Customer AQL: ${this.aql.fileTitle}` : 'Customer AQL document';
    }
    handleOpenAqlFile() {
        if (!this.aql || !this.aql.fileId) {
            return;
        }
        this[NavigationMixin.Navigate]({
            type: 'standard__namedPage',
            attributes: { pageName: 'filePreview' },
            state: { selectedRecordId: this.aql.fileId }
        });
    }

    /**
     * UFRS-40: read-only material specification from the product. BA review #8: shown only on hover /
     * focus of the product name (centred banner in the Glass / mold card), like the India screen.
     */
    get materialSpec() {
        const p = this.ctx.product || {};
        if (!p.ProductCode && !p.Name) {
            return [];
        }
        const yn = (v) => (v === true ? 'Yes' : v === false ? 'No' : v);
        const rows = [
            ['Material #', p.ProductCode],
            ['Drawing', p.Drawing_No__c],
            ['MRN', p.MRN_No__c],
            ['Glass type', p.Glass_Type__c],
            ['Colour', p.Glass_Colour__c],
            ['Sort', p.Sort_Code__c],
            ['Shape', p.Shape__c],
            ['External treatment', p.External_Treatment__c],
            ['Internal treatment', p.Internal_Treatment__c],
            ['Packaging style', p.Packaging_Style__c],
            ['Neck finish', p.Neck_Finish__c],
            ['Fire polish', yn(p.Fire_Polish__c)],
            ['Weight (g)', p.Weight__c],
            ['Capacity', p.Capacity__c],
            ['Height', p.Height__c],
            ['Diameter', p.Diameter__c]
        ];
        return rows
            .filter((r) => r[1] !== null && r[1] !== undefined && r[1] !== '' && r[1] !== '—')
            .map((r, i) => ({ uid: `sp${i}`, label: r[0], value: String(r[1]) }));
    }
    get hasMaterialSpec() {
        return this.materialSpec.length > 0;
    }

    // ------------------------------------------------------------ competitor (UFRS-31)

    // 04-Dec-2026 UAT: no separate "Set" button - the choice is held here and saved by the main Save.

    /** Competitor dropdown: this opportunity's competitors. */
    handleCompetitorSelect(event) {
        this._dirty = true;
        this.competitorDraft = event.target.value || '';
    }
    /** Opens the inline "New competitor" row (company picker + country of origin). */
    openNewCompetitor() {
        this.newComp = { open: true, masterId: null, origin: '' };
    }
    cancelNewCompetitor() {
        this.newComp = { open: false, masterId: null, origin: '' };
    }
    handleNewCompMaster(event) {
        this._dirty = true;
        this.newComp = { ...this.newComp, masterId: event.detail.recordId || null };
    }
    handleNewCompOrigin(event) {
        this._dirty = true;
        this.newComp = { ...this.newComp, origin: event.target.value };
    }
    get newCompOpen() {
        return this.newComp.open;
    }

    /** Competitor cell: dropdown of the opportunity's competitors + "New competitor". */
    competitorCell(base) {
        const options = this.lookups.competitors || [];
        const savedId = this.ctx.competitor.id || '';
        const value = this.competitorDraft !== undefined ? this.competitorDraft : savedId;
        const match = options.find((o) => o.value === value);
        const display = match ? match.label : this.ctx.competitor.name || '';
        if (this.isLocked) {
            return this.readCell(base, display);
        }
        return {
            ...base,
            isCompetitor: true,
            hasCompOptions: options.length > 0,
            noCompOptions: options.length === 0,
            compOptions: [
                { key: 'c-none', value: '', label: '— None —', selected: !value },
                ...options.map((o) => ({ key: `c-${o.value}`, value: o.value, label: o.label, selected: o.value === value }))
            ],
            selectedLabel: display || 'Select…',
            selTextClass: display ? 'sel-text' : 'sel-text ph'
        };
    }

    // ------------------------------------------------------------ PDF preview / Send (04-Dec-2026 UAT)

    openPreview() {
        this.showPreview = true;
    }
    openSend() {
        if (this._dirty) {
            this.toast('Save first', 'Save your changes before sending the quote.', 'warning');
            return;
        }
        this.showSend = true;
    }
    closeModals() {
        this.showPreview = false;
        this.showSend = false;
    }
    get modalOpen() {
        return this.showPreview || this.showSend;
    }
    get modalTitle() {
        return this.showSend ? 'Send quote to customer' : 'Quote PDF preview';
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    errMsg(e) {
        return (e && e.body && e.body.message) || (e && e.message) || 'Unexpected error.';
    }

    // ------------------------------------------------------------ input handlers (all mark the screen dirty)

    handleInput(event) {
        const { key, scope } = event.target.dataset;
        this.routeInput(key, scope, event.target.value);
    }
    handleNativeSelect(event) {
        const { key, scope } = event.target.dataset;
        this.routeInput(key, scope, event.target.value);
    }
    handleCheck(event) {
        this.routeInput(event.target.dataset.key, event.target.dataset.scope, event.target.checked);
    }
    handleDate(event) {
        this.routeInput(event.target.dataset.key, event.target.dataset.scope, event.target.value);
    }

    /** Routes an edited value to the right draft (quote or line). */
    routeInput(key, scope, value) {
        if (!key) {
            return;
        }
        this._dirty = true;
        if (scope === 'line') {
            const path = ROW_BY_KEY[key] && ROW_BY_KEY[key].path;
            if (path) {
                this.lineDraft = { ...this.lineDraft, [path]: value };
                // Changing the pallet replaces Qty per pallet & Pallet height (null clears them).
                if (key === 'palletUom') {
                    const pk = this.linePacking();
                    const pal = pk && pk.pallets ? pk.pallets.find((p) => p.code === value) : null;
                    this.lineDraft = {
                        ...this.lineDraft,
                        Qty_Per_Pallet__c: pal && pal.pieces != null ? pal.pieces : null,
                        Pallet_Height_In__c: pal && pal.height != null ? this.toInches(pal.height, pal.heightUnit) : null
                    };
                }
            }
        } else {
            this.draft = { ...this.draft, [key]: value };
        }
    }

    handleTierInput(event) {
        const { id, field } = event.target.dataset;
        this._dirty = true;
        this.tiers = this.tiers.map((t) => (t.uid === id ? { ...t, [field]: event.target.value } : t));
    }

    /** BA review #13.5: on leaving the MOQ box, snap it UP to whole pallets so the rep sees the real quantity. */
    handleTierBlur(event) {
        const { id, field } = event.target.dataset;
        if (field !== 'moq') {
            return;
        }
        const qpp = this._qtyPerPallet;
        this.tiers = this.tiers.map((t) => {
            if (t.uid !== id) {
                return t;
            }
            const n = this.numOf(t.moq);
            if (n <= 0) {
                return t;
            }
            const rounded = qpp > 0 ? Math.ceil(n / qpp) * qpp : n;
            if (rounded !== n) {
                this.toast(
                    'MOQ rounded up to full pallets',
                    `${this.fmtNum(n)} → ${this.fmtNum(rounded)} pcs (${rounded / qpp} pallets of ${this.fmtNum(qpp)}).`,
                    'info'
                );
            }
            return { ...t, moq: this.fmtNum(rounded) };
        });
    }

    addMoq() {
        if (this.tiers.length >= 5) {
            return;
        }
        this._dirty = true;
        this.tiers = [...this.tiers, this.blankTier()];
    }

    removeMoq(event) {
        const id = event.target.dataset.id;
        this._dirty = true;
        this.tiers = this.tiers.filter((t) => t.uid !== id);
        if (!this.tiers.length) {
            this.tiers = [this.blankTier()];
        }
    }

    get addDisabled() {
        return this.tiers.length >= 5 || !this.tiersLoaded;
    }

    // ------------------------------------------------------------ header

    get quoteNumber() {
        return this.readPath('QuoteNumber') || '';
    }
    get accountName() {
        return this.readPath('Account.Name') || '—';
    }
    get status() {
        return this.statusLabel(this.rawStatus);
    }
    /** 04-Dec-2026 UAT: one set of status names everywhere - the Quote record's own status. */
    statusLabel(raw) {
        return raw || '—';
    }
    /** Country wording for remarks / terms ('Canada' for Canada quotes, else the US). */
    get countryName() {
        return this.region === 'Canada' ? 'Canada' : 'the US';
    }
    get region() {
        return this.readPath('Region__c') || '';
    }
    get regionLabel() {
        return this.region || 'Not set';
    }
    get wrongRegion() {
        return !!this.record && !US_REGION_SET.has(this.region);
    }

    // ------------------------------------------------------------ calc inputs

    lineVal(field) {
        const d = this.lineDraft[field];
        return d !== undefined && d !== '' ? d : this.ctx.line[field];
    }
    quoteVal(path) {
        const k = QUOTE_PATH_KEY[path];
        if (k && this.draft[k] !== undefined && this.draft[k] !== '') {
            return this.draft[k];
        }
        return this.readPath(path);
    }
    numOf(v) {
        if (v === null || v === undefined || v === '') {
            return 0;
        }
        const n = Number(String(v).replace(/[^0-9.-]/g, ''));
        return isNaN(n) ? 0 : n;
    }
    get _qtyPerPallet() {
        return this.numOf(this.lineVal('Qty_Per_Pallet__c'));
    }
    get _palletsPerContainer() {
        return this.numOf(this.lineVal('Pallets_Per_Container__c'));
    }
    get _qtyPerContainer() {
        return this._qtyPerPallet * this._palletsPerContainer;
    }
    get _freightPerContainer() {
        return this.numOf(this.lineVal('Freight_Per_Container__c'));
    }
    get _weightGrams() {
        return this.numOf(this.ctx.product.Weight__c);
    }
    get _tariffPct() {
        return this.numOf(this.lineVal('Tariff_Percentage__c'));
    }
    get _tariffMode() {
        return this.lineVal('Tariff_Entry_Mode__c') || 'Percent';
    }
    /** UFRS-22: the effective tariff %, derived from the entry mode and the first tier's glass price. */
    get _effectiveTariffPct() {
        const ref = this._firstQuoted;
        if (this._tariffMode === 'Value') {
            const val = this.numOf(this.lineVal('Tariff_Value_Per_M__c'));
            return ref > 0 ? (val / ref) * 100 : 0;
        }
        return this._tariffPct;
    }
    get _targetPrice() {
        return this.numOf(this.quoteVal('Target_Price__c'));
    }
    get _firstQuoted() {
        const t = this.tiers.find((x) => this.numOf(x.quoted) > 0);
        return t ? this.numOf(t.quoted) : 0;
    }
    get _freightPerM() {
        const qpc = this._qtyPerContainer;
        return qpc > 0 ? (this._freightPerContainer / qpc) * 1000 : 0;
    }

    // ------------------------------------------------------------ layout

    get layoutRows() {
        return US_LAYOUT.map((keys) => ({
            key: keys.join('-'),
            // MOQ grid + Packing share a wide/narrow row (#25); other rows are even columns.
            rowClass: keys.includes('moqs') ? 'cardrow moqrow' : `cardrow cols-${keys.length}`,
            cards: keys.map((k) => this.buildCard(BY_KEY[k]))
        }));
    }

    buildCard(section) {
        // Glass / mold card: centred product banner (spec on hover, BA review #8) then the fields
        if (section.key === 'glass') {
            const p = this.ctx.product || {};
            return {
                key: section.key,
                title: section.title,
                note: section.note,
                isGlass: true,
                isField: true,
                isGrid: false,
                cardClass: 'card',
                cells: section.rows.map((row) => this.toCell(row)).filter((c) => !c.hidden),
                productName: p.Name || '',
                productCode: p.ProductCode || '',
                hasProduct: !!(p.Name || p.ProductCode),
                spec: this.materialSpec,
                hasSpec: this.hasMaterialSpec
            };
        }
        if (section.type === 'grid') {
            const qpp = this._qtyPerPallet;
            const qpc = this._qtyPerContainer;
            const w = this._weightGrams;
            const readOnly = this.isLocked;
            return {
                key: section.key,
                title: section.title,
                note: section.note,
                isGrid: true,
                cardClass: 'card',
                columns: section.columns,
                readOnly,
                editable: !readOnly,
                moqHint: section.moqHint,
                priceHint: section.priceHint,
                tiers: this.tiers.map((t, i) => {
                    const moqNum = this.numOf(t.moq);
                    let pallets = null;
                    let roundedMoq = moqNum;
                    if (qpp > 0 && moqNum > 0) {
                        pallets = Math.ceil(moqNum / qpp); // BA review #13.5: never below the ask
                        roundedMoq = pallets * qpp;
                    }
                    const qt = this.numOf(t.quoted);
                    const pct = this._effectiveTariffPct;
                    return {
                        uid: t.uid,
                        tier: `T${i + 1}`,
                        moq: t.moq,
                        quoted: t.quoted,
                        moqText: moqNum > 0 ? this.fmtNum(moqNum) : '—',
                        quotedText: qt > 0 ? `$ ${this.fmtMoney(qt)}` : '—',
                        pallets: pallets ? `${pallets} · ${this.fmtNum(roundedMoq)} pcs` : '—',
                        containers: qpc > 0 && roundedMoq > 0 ? (roundedMoq / qpc).toFixed(1) : '—',
                        incl: qt > 0 && pct > 0 ? `$ ${this.fmtMoney(qt * (1 + pct / 100))}` : '—',
                        perTon: qt > 0 && w > 0 ? `$ ${this.fmtMoney((qt * 1000) / w)}` : '—'
                    };
                }),
                addDisabled: this.addDisabled,
                footnote: section.footnote
            };
        }
        return {
            key: section.key,
            title: section.title,
            note: section.note,
            isGrid: false,
            isField: true,
            cardClass: section.wide ? 'card wide' : 'card',
            cells: section.rows.map((row) => this.toCell(row)).filter((c) => !c.hidden)
        };
    }

    /** A read-only cell: value in a white box, or a greyed dash when empty (BA review #3/#4/#6). */
    readCell(base, text) {
        const has = text !== null && text !== undefined && text !== '' && text !== '—';
        return { ...base, isRead: true, text: has ? text : '—', textClass: has ? 'cell-val' : 'cell-val muted' };
    }

    /** Options for a select row: lookups (#14), the product's pallets, or the org picklist. */
    optionsFor(row) {
        if (LOOKUP_OPTIONS[row.key]) {
            return this.lookups[LOOKUP_OPTIONS[row.key]] || [];
        }
        if (row.key === 'palletUom') {
            return this.palletOptions;
        }
        return this.picklists[row.path] || [];
    }

    toCell(row) {
        const base = {
            key: row.key,
            scope: row.scope,
            label: row.label,
            help: row.help,
            hasHelp: !!row.help,
            lock: row.lock,
            placeholder: cleanPh(row.placeholder),
            cellClass: row.span ? 'cell span' : 'cell',
            hidden: false,
            isRead: false,
            isCalc: false,
            isText: false,
            isTextarea: false,
            isPicker: false,
            isSelect: false,
            isCheckbox: false,
            isDate: false,
            isCompetitor: false,
            hasError: false,
            errorText: ''
        };

        // BA review #11: show only the tariff box that matches the entry mode
        if (row.key === 'tariffPct' && this._tariffMode === 'Value') {
            return { ...base, hidden: true };
        }
        if (row.key === 'tariffValue' && this._tariffMode !== 'Value') {
            return { ...base, hidden: true };
        }

        // 04-Dec-2026 UAT: a field that could not be loaded says so inline instead of a silent dash
        const loadErr = this.loadErrorFor(row);
        if (loadErr) {
            return { ...this.readCell(base, ''), hasError: true, errorText: loadErr };
        }

        // Competitor: dropdown of this opportunity's competitors + "New competitor"; saved by the main Save
        if (row.key === 'competitor') {
            return this.competitorCell(base);
        }

        // T&C template follows the quote's country
        if (row.key === 'tcTemplate') {
            return this.readCell(base, this.region === 'Canada' ? 'Canada terms' : 'US standard terms');
        }
        // Status shows the US label for the current (shared) status value
        if (row.key === 'status') {
            return this.readCell(base, this.rawStatus ? this.statusLabel(this.rawStatus) : '');
        }
        // calculated cells
        if (row.scope === 'calc' || row.control === 'calc') {
            const text = this.calc(row.key);
            const has = text && text !== '—';
            return { ...base, isCalc: true, text: has ? text : '—', textClass: has ? 'cell-val calc' : 'cell-val calc muted' };
        }

        const raw = this.rawBase(row);
        const has = raw !== null && raw !== undefined && raw !== '';
        const valueText = has ? this.format(raw, row.fmt) : '';
        const draftVal = this.draftOf(row);

        // Selects: value / display label resolved once (also used by the read-only rendering)
        if (row.control === 'select') {
            const options = this.optionsFor(row);
            const value = draftVal !== undefined ? draftVal || '' : has ? String(raw) : '';
            const match = options.find((o) => o.value === value);
            let display = match ? match.label : value;
            if (!match && LOOKUP_NAME_PATH[row.key] && value) {
                display = this.readPath(LOOKUP_NAME_PATH[row.key]) || value;
            }
            // read-only when: segment-head-only without the permission, quote locked, or nothing to choose from (#4/#6)
            if ((row.lock && !hasSegmentHead) || this.isLocked || !options.length) {
                return this.readCell(base, display);
            }
            const optionList = [
                { key: 'opt-none', value: '', label: '— None —', selected: !value },
                ...options.map((o) => ({ key: `opt-${o.value}`, value: o.value, label: o.label, selected: o.value === value }))
            ];
            return {
                ...base,
                isSelect: true,
                optionList,
                selectedLabel: display || 'Select…',
                selTextClass: display ? 'sel-text' : 'sel-text ph'
            };
        }

        // Segment-head-only fields are read-only unless the user has the US_Quote_Segment_Head permission (UFRS-29)
        if ((row.lock && !hasSegmentHead) || row.control === 'read') {
            return this.readCell(base, valueText);
        }

        if (row.dtype === 'checkbox') {
            const v = draftVal !== undefined ? draftVal : raw;
            const checked = v === true || ['true', 'yes', '1', 'y', 'checked'].includes(String(v).toLowerCase());
            if (this.isLocked) {
                return this.readCell(base, checked ? 'Yes' : 'No');
            }
            return { ...base, isCheckbox: true, checked };
        }
        if (row.dtype === 'date') {
            const v = draftVal !== undefined ? draftVal : raw;
            if (this.isLocked) {
                return this.readCell(base, v ? this.format(v, 'date') : '');
            }
            return { ...base, isDate: true, value: this.toDateValue(v) };
        }

        const value = draftVal !== undefined && draftVal !== '' ? draftVal : valueText;
        if (this.isLocked) {
            return this.readCell(base, value);
        }
        let boxClass = row.control === 'textarea' ? 'inp area' : 'inp';
        if (row.create) {
            boxClass += ' create';
        }
        return { ...base, isTextarea: row.control === 'textarea', isText: row.control !== 'textarea', value, boxClass };
    }

    /** Inline load error for a row, or null (missing field access, failed context or option load). */
    loadErrorFor(row) {
        if (CTX_SCOPES.has(row.scope) && this.ctxError) {
            return this.ctxError;
        }
        if ((LOOKUP_OPTIONS[row.key] || row.key === 'competitor') && this.lookupError) {
            return this.lookupError;
        }
        if (row.scope === 'quote' && row.path && this.fieldMissing(row.path)) {
            return 'No access to this field. Contact your admin.';
        }
        return null;
    }

    /** True when the loaded record lacks a field the screen asked for (the rep has no access to it). */
    fieldMissing(path) {
        if (!this.record) {
            return false;
        }
        const fields = this.record.fields || {};
        if (path.indexOf('.') === -1) {
            return !(path in fields);
        }
        const [rel, child] = path.split('.');
        if (!(rel in fields)) {
            return true;
        }
        const relVal = fields[rel].value;
        return !!(relVal && relVal.fields && !(child in relVal.fields));
    }

    /** A date value as YYYY-MM-DD for a date input. */
    toDateValue(v) {
        if (!v) {
            return '';
        }
        const d = new Date(v);
        if (isNaN(d.getTime())) {
            return String(v);
        }
        return d.toISOString().slice(0, 10);
    }

    /** Raw stored value for a row, by scope (no draft applied). */
    rawBase(row) {
        if (!row.path) {
            return null;
        }
        switch (row.scope) {
            case 'line':
                return this.ctx.line[row.path];
            case 'product':
                return this.ctx.product[row.path];
            case 'competitor':
                return this.ctx.competitor[row.path];
            default:
                return this.readPath(row.path);
        }
    }

    /** Draft (unsaved) value for an editable row, or undefined. */
    draftOf(row) {
        if (row.scope === 'line') {
            return this.lineDraft[row.path];
        }
        return this.draft[row.key];
    }

    /** Computes the value for a calculated row key. */
    calc(key) {
        switch (key) {
            case 'qtyPerContainer': {
                const v = this._qtyPerContainer;
                return v > 0 ? this.fmtNum(v) : '—';
            }
            case 'containersYear': {
                const annual = this.numOf(this.quoteVal('Annual_Quantity__c'));
                const qpc = this._qtyPerContainer;
                return annual > 0 && qpc > 0 ? (annual / qpc).toFixed(1) : '—';
            }
            case 'palletWeight': {
                const pal = this.selectedUsPallet;
                return pal && pal.weight != null ? `${pal.weight} ${pal.weightUnit || ''}`.trim() : '—';
            }
            case 'deliveredM': {
                const q = this._firstQuoted;
                if (q <= 0) {
                    return '—';
                }
                return `$ ${this.fmtMoney(q + this._freightPerM)}`;
            }
            case 'landedM': {
                const t = this._targetPrice;
                if (t <= 0) {
                    return '—';
                }
                return `$ ${this.fmtMoney(t * (1 + this._effectiveTariffPct / 100) + this._freightPerM)}`;
            }
            case 'tariffOther': {
                const ref = this._firstQuoted;
                if (ref <= 0) {
                    return '—';
                }
                if (this._tariffMode === 'Value') {
                    const val = this.numOf(this.lineVal('Tariff_Value_Per_M__c'));
                    return val > 0 ? `${((val / ref) * 100).toFixed(2)} %` : '—';
                }
                const pct = this._tariffPct;
                return pct > 0 ? `$ ${this.fmtMoney((ref * pct) / 100)}` : '—';
            }
            case 'autoRemarks': {
                const parts = [];
                if (String(this.lineVal('Tariff_Recovery__c')) === 'Yes') {
                    parts.push(`Tariff recovery is based on the tariff in effect when the shipment arrives in ${this.countryName}.`);
                }
                const qpc = this._qtyPerContainer;
                if (qpc > 0) {
                    parts.push(`Container qty ${this.fmtNum(qpc)}.`);
                }
                return parts.length ? parts.join(' ') : '—';
            }
            case 'deliveryTerms': {
                const inco = this.quoteVal('Inco_Term__c');
                const from = this.quoteVal('Shipping_From__c');
                let to = this.quoteVal('Inco_Location__c');
                if (!to) {
                    const ship = this.readPath('Account_Ship_to_Address__c');
                    to = ship ? this.format(ship, 'text') : '';
                }
                if (!inco && !from) {
                    return '—';
                }
                return `${inco || 'INCO'} from ${from || 'shipping point'} to ${to || 'destination'}`;
            }
            default:
                return '—';
        }
    }

    fmtNum(n) {
        return Math.round(n).toLocaleString();
    }
    /** '36000' -> '36,000' for the MOQ boxes (blank stays blank). */
    fmtIntText(v) {
        const n = this.numOf(v);
        return n > 0 ? this.fmtNum(n) : '';
    }
    fmtMoney(n) {
        return Number(n).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    }

    format(value, fmt) {
        if (fmt === 'date') {
            const d = new Date(value);
            return isNaN(d.getTime()) ? String(value) : d.toLocaleDateString();
        }
        if (fmt === 'number' && value !== '' && !isNaN(Number(value))) {
            return Number(value).toLocaleString();
        }
        if (fmt === 'currency' && value !== '' && !isNaN(Number(value))) {
            return `$ ${this.fmtMoney(Number(value))}`;
        }
        // some formula fields (e.g. the ship-to address) return HTML line breaks
        return String(value)
            .replace(/<br\s*\/?>/gi, ', ')
            .replace(/<[^>]+>/g, '')
            .replace(/(,\s*)+/g, ', ')
            .replace(/^[\s,]+|[\s,]+$/g, '')
            .trim();
    }

    /** Reads a Quote-relative path (one relationship hop) from the loaded record. */
    readPath(path) {
        if (!this.record || !path) {
            return null;
        }
        const fields = this.record.fields || {};
        if (path.indexOf('.') === -1) {
            return fields[path] ? fields[path].value : null;
        }
        const [rel, child] = path.split('.');
        const relVal = fields[rel] && fields[rel].value;
        if (relVal && relVal.fields && relVal.fields[child]) {
            return relVal.fields[child].value;
        }
        return null;
    }
}