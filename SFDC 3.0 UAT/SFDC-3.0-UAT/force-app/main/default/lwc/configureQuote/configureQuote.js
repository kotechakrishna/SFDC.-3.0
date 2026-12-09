import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference, NavigationMixin } from 'lightning/navigation';
import { getPicklistValuesByRecordType } from 'lightning/uiObjectInfoApi';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import LOCALE from '@salesforce/i18n/locale';
import QUOTE_OBJECT from '@salesforce/schema/Quote';
import QUOTE_LINE_ITEM_OBJECT from '@salesforce/schema/QuoteLineItem';
import getQuoteConfig from '@salesforce/apex/ConfigureQuoteController.getQuoteConfig';
import getPricing from '@salesforce/apex/ConfigureQuoteController.getPricing';
import saveConfigurationWithPricing from '@salesforce/apex/ConfigureQuoteController.saveConfigurationWithPricing';
import submitForApproval from '@salesforce/apex/ConfigureQuoteController.submitForApproval';
import getQuoteApprovers from '@salesforce/apex/ConfigureQuoteController.getQuoteApprovers';
import PgpSubmitApprovalModal from 'c/pgpSubmitApprovalModal';
import fetchQuotePrice from '@salesforce/apex/SAPIntegration.fetchQuotePrice';
import getMaterialMinMax from '@salesforce/apex/MaterialPricingService.getMaterialMinMax';
import PgpSapPricingModal from 'c/pgpSapPricingModal';
import QuoteConfigModel, { LINE } from 'c/pgpQuoteConfigModel';
import {
    HEADER_DETAIL_KEYS, SAP_SYNC_FIELD, PRODUCT_SECTIONS, ROW_INDEX, SAP_POPUP_ROWS,
    MOQ_INFO_SECTIONS, PRODUCT_INFO_KEYS, MOQ_TERMS_SECTIONS, MOQ_LABELS, MOQ_GRID_ROWS, DEFAULT_MOQ_COUNT, PRICING_METHOD_FIELD, PRICING_METHODS,
    collectFieldPaths
} from 'c/pgpQuoteConfigSchema';
import { getPath, orDash, picklistMap, reduceError, showToast, toNumber, setShowCurrencySymbol } from 'c/pgpUtils';
import getShowCurrencySymbol from '@salesforce/apex/PgpPriceQuotationController.getShowCurrencySymbol';

/** Master record type - returns every picklist value of the object. */
const MASTER_RECORD_TYPE_ID = '012000000000000AAA';
const TOTAL_ROWS = new Set(['totalPer1000', 'totalAfterTax', 'moqTotal', 'moqAfterTax']);
const GRAND_ROWS = new Set(['totalAfterTax', 'moqAfterTax']);
/** Rows shown in light blue: choosing a value reveals more fields. */
const HIGHLIGHT_ROWS = new Set(['decorationType']);
const PRICE_NOTE = 'All prices are per 1000 pcs';
/** Status pill colour per quote status. */
const STATUS_TONE = {
    Draft: 'neutral',
    'Approval required': 'warn',
    'Under Review': 'warn',
    'Costing Pricing Approved': 'ok',
    'Presented to Customer': 'info',
    'Customer Accepted': 'ok',
    'Costing Pricing Rejected': 'bad',
    'Customer Denied': 'bad'
};
const FIELD_PATHS = collectFieldPaths();
const round2 = (n) => Math.round(n * 100) / 100;
/** Help for MOQ grid rows that have no screen row of their own. */
const GRID_HELP = {
    inc: 'Calculated / entered: % change of each MOQ price over MOQ 1. Use: shows the step-up between MOQ tiers.',
    glassQty: 'Source: defaults to the MOQ quantity, editable when Decoration = Yes. Use: minimum quantity for decoration (Decoration MOQ).',
    gridTotal: 'Calculated: Plain Glass + all decoration prices + Packing / Palletisation, per 1000 pcs, for each MOQ.'
};

export default class ConfigureQuote extends NavigationMixin(LightningElement) {
    screen = 'sel';
    isBusy = false;
    busyText = '';
    errorMessage;

    model;
    picklists = {};
    /** Product shown on the one-product-per-screen pages (MOQ-Based and Product-Based). */
    moqIndex = 0;

    // view state (rebuilt by refreshView after every change)
    summary = {};
    headerDetailFields = [];
    matrixColumns = [];
    matrixSections = [];
    productTotals = [];
    product = {};
    moq = {};

    _recordId;

    /** Quote Id; loads once it arrives. */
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

    /** Full page: /lightning/cmp/c__configureQuote?c__recordId=<QuoteId> (see c/configureQuoteLauncher). */
    @wire(CurrentPageReference)
    wiredPageRef(pageRef) {
        const id = pageRef && pageRef.state && pageRef.state.c__recordId;
        if (id) {
            this.recordId = id;
        }
    }

    @wire(getPicklistValuesByRecordType, { objectApiName: QUOTE_OBJECT, recordTypeId: MASTER_RECORD_TYPE_ID })
    wiredQuotePicklists({ data }) {
        this.applyPicklists('Quote', data);
    }

    @wire(getPicklistValuesByRecordType, { objectApiName: QUOTE_LINE_ITEM_OBJECT, recordTypeId: MASTER_RECORD_TYPE_ID })
    wiredLinePicklists({ data }) {
        this.applyPicklists(LINE, data);
    }

    applyPicklists(object, data) {
        if (!data) {
            return;
        }
        this.picklists = { ...this.picklists, [object]: picklistMap(data) };
        if (this.model) {
            this.model.picklists = this.picklists;
            this.refreshView();
        }
    }

    // ================================================================== loading

    async load() {
        if (!this._recordId) {
            return;
        }
        this.setBusy(true, 'Loading quote...');
        try {
            try {
                setShowCurrencySymbol(await getShowCurrencySymbol());
            } catch (e) {
                /* default: no symbol */
            }
            const [data, pricing] = await Promise.all([
                getQuoteConfig({
                    quoteId: this._recordId,
                    quoteFields: FIELD_PATHS.quoteFields,
                    lineFields: FIELD_PATHS.lineFields
                }),
                getPricing({ quoteId: this._recordId, pricingFields: FIELD_PATHS.pricingFields })
            ]);
            const previous = this.model;
            this.applyTaxSetting(data.taxSetting);
            this.model = new QuoteConfigModel(data, LOCALE, this.picklists, previous ? previous.locals : {}, pricing);
            if (previous) {
                // Keep unsaved edits across reloads (SAP sync).
                this.model.adoptDrafts(previous);
            }
            // UFRS-25/33/48: default pallet & Qty per pallet from Unit of Measure (after adoptDrafts so edits win).
            this.model.applyPackingDefaults();
            this.errorMessage = undefined;
            if (!previous) {
                // A quote that already has a pricing method opens straight on that screen (16-Oct-2026).
                const saved = Object.keys(PRICING_METHODS)
                    .find((k) => PRICING_METHODS[k] === getPath(this.model.quote, PRICING_METHOD_FIELD));
                if (saved && this.model.lines.length) {
                    this.screen = saved;
                }
            }
            this.refreshView();
        } catch (e) {
            this.errorMessage = reduceError(e);
        } finally {
            this.setBusy(false);
        }
    }

    /**
     * Tax / tariff defaults for the customer country (Quote_Tax_Setting__mdt, 28-Oct-2026): used when a
     * line has no Tax % / Tariff % yet; the labels name the country's tax (GST, VAT, Sales Tax).
     */
    applyTaxSetting(ts) {
        if (!ts) {
            return;
        }
        const where = ts.country ? ` for ${ts.country}` : '';
        ROW_INDEX.taxPct.defaultValue = ts.taxPercent;
        ROW_INDEX.taxPct.label = `Tax - ${ts.taxLabel} (%)`;
        ROW_INDEX.taxPct.hint = `(Default ${ts.taxPercent}%${where}, editable)`;
        ROW_INDEX.tariffPct.defaultValue = ts.tariffPercent;
        ROW_INDEX.tariffPct.label = `${ts.tariffLabel} (%)`;
        ROW_INDEX.tariffPct.hint = `(Default ${ts.tariffPercent}%${where}, editable)`;
    }
    refreshView() {
        if (!this.model) {
            return;
        }
        this.headerDetailFields = this.model.gridFields(HEADER_DETAIL_KEYS, null, { header: true });
        this.buildSummary();
        this.buildProductMatrix();
        this.buildMoqView();
    }

    // ================================================================== getters

    get isLoaded() {
        return !!this.model;
    }
    get isSelection() {
        return this.screen === 'sel';
    }
    get isProductScreen() {
        return this.screen === 'mp';
    }
    get isMoqScreen() {
        return this.screen === 'moq';
    }
    get hasProducts() {
        return this.isLoaded && this.model.lines.length > 0;
    }
    get noProducts() {
        return this.isLoaded && this.model.lines.length === 0;
    }
    get isLocked() {
        return this.isLoaded && this.model.isLocked;
    }
    get canEdit() {
        return this.isLoaded && !this.model.isLocked;
    }
    get lockedMessage() {
        return `This quote is "${this.model.status}". Lines can only be changed while the quote is Draft or Costing Pricing Rejected, so the configuration is read-only.`;
    }
    /** Pricing method saved on the quote (Product-Based / MOQ-Based), for the Selection cards. */
    get currentMethod() {
        return this.isLoaded ? getPath(this.model.quote, PRICING_METHOD_FIELD) : null;
    }
    get isProductMethod() {
        return this.currentMethod === PRICING_METHODS.mp;
    }
    get isMoqMethod() {
        return this.currentMethod === PRICING_METHODS.moq;
    }
    /** Once a pricing method is saved only its card is offered (16-Oct-2026). */
    get showProductCard() {
        return !this.currentMethod || this.isProductMethod;
    }
    get showMoqCard() {
        return !this.currentMethod || this.isMoqMethod;
    }
    get priceNote() {
        return PRICE_NOTE;
    }
    get saveDisabled() {
        return this.isBusy || this.isLocked || !this.model || !this.model.isDirty;
    }
    get submitDisabled() {
        return this.isBusy || this.isLocked;
    }

    // ================================================================== navigation

    handleNavigate(event) {
        this.screen = event.currentTarget.dataset.screen;
        this.scrollTop();
    }

    scrollTop() {
        const root = this.template.querySelector('.cq-root');
        if (root) {
            root.scrollIntoView({ block: 'start' });
        }
    }

    /** Back to the Quote record page. */
    handleBackToQuote() {
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: this._recordId, objectApiName: 'Quote', actionName: 'view' }
        });
    }

    // ================================================================== screen 1 - header

    /** Summary banner at the top of Screen 1. */
    buildSummary() {
        const m = this.model;
        this.summary = {
            name: m.quote.Name,
            number: m.quote.QuoteNumber,
            account: getPath(m.quote, 'Account.Name'),
            customerCode: getPath(m.quote, 'Sold_to__c'),
            csr: getPath(m.quote, 'CSR__c'),
            // quote revisions (Final Design Quote, 19-Oct-2026): 'Rev 2 · previous <name>' from revision 2 on
            revision: Number(getPath(m.quote, 'Revision_Number__c')) > 1
                ? `Rev ${getPath(m.quote, 'Revision_Number__c')}` + (getPath(m.quote, 'Previous_Quote__r.Name') ? ` · previous ${getPath(m.quote, 'Previous_Quote__r.Name')}` : '')
                : null,
            status: m.status || 'Draft',
            statusClass: `pill pill-${STATUS_TONE[m.status] || 'neutral'}`
        };
    }

    /** Quote-level fields (Screen 1 card and the bars above the tables). */
    handleHeaderChange(event) {
        const { key, value } = event.detail;
        this.model.setRowValue(ROW_INDEX[key], null, value);
        this.refreshView();
    }

    // ================================================================== screen 2 - products

    /** Product Information pop-up rows for one line (label / formatted value). */
    productInfo(line, extra = []) {
        const m = this.model;
        return PRODUCT_INFO_KEYS.map((key) => {
            const row = ROW_INDEX[key];
            const cell = m.cell(row, line, key);
            return { key, label: row.label, value: orDash(cell.display) };
        }).concat(extra);
    }

    /** Column header for one quote line (Product-Based table and MOQ table). */
    lineColumn(line, number) {
        const synced = this.isSynced(line);
        return {
            key: line.Id,
            number,
            title: this.lineName(line),
            info: this.productInfo(line),

            // minimal: one quiet status text + one icon that opens the SAP popup for this line
            subtitle: this.syncTiny(line), // short so the one-line header fits
            subtitleClass: synced ? 'ok' : 'muted',
            actions: [{ name: 'sync', iconName: 'utility:refresh', title: 'SAP prices for this line' }]
        };
    }

    /** Opens the SAP popup for the product shown in the MOQ header bar. */
    handleBannerSync() {
        const view = this.isProductScreen ? this.product : this.moq;
        if (view && view.lineId) {
            this.openSapPricing(view.lineId);
        }
    }
    /** One product per screen with Previous / Save Draft & Next, like the MOQ screen (16-Oct-2026). Totals cover all lines. */
    buildProductMatrix() {
        const m = this.model;
        const lines = m.lines;
        if (lines.length) {
            const index = Math.min(this.moqIndex, lines.length - 1);
            const line = lines[index];
            this.matrixColumns = [this.lineColumn(line, index + 1)];
            this.matrixSections = this.sections(PRODUCT_SECTIONS, [[line, line.Id]]);
            this.product = {
                index,
                lineId: line.Id,
                steps: lines.map((l) => ({ label: this.lineName(l) })),
                stepCount: `${index + 1} of ${lines.length}`,
                stepNumber: index + 1,
                productName: this.lineName(line),
                productInfo: this.productInfo(line, [{ key: 'currency', label: 'Currency', value: orDash(m.currencyCode) }]),
                total: m.format(m.value(ROW_INDEX.totalPer1000, line), 'currency'),
                syncLabel: this.syncShort(line),
                syncClass: this.isSynced(line) ? 'pb-st ok' : 'pb-st',
                isFirst: index === 0,
                nextLabel: index === lines.length - 1 ? 'Save Draft & Finish' : 'Save Draft & Next Product'
            };
        } else {
            this.matrixColumns = [];
            this.matrixSections = [];
            this.product = {};
        }

        let qty = 0;
        let goods = 0;
        let dev = 0;
        lines.forEach((line) => {
            const q = m.lineNumber(line, 'Quantity') || 0;
            qty += q;
            goods += (m.value(ROW_INDEX.totalPer1000, line) * q) / 1000;
            dev += m.value(ROW_INDEX.totalDev, line);
        });
        const fmt = (v) => m.format(v, 'currency');
        this.productTotals = [
            { key: 'products', label: 'Line Items', value: String(lines.length) },
            { key: 'qty', label: 'Total Qty (pcs)', value: m.format(qty, 'number') || '0' },
            { key: 'goods', label: 'Glass + Deco Value', value: fmt(goods) },
            { key: 'dev', label: 'Development Charges', value: fmt(dev) },
            { key: 'grand', label: 'Estimated Quote Value', value: fmt(goods + dev), grand: true }
        ];
    }

    /** The Decoration section opens expanded when any shown line has Decoration = Yes (14-Nov feedback). */
    decorationOn(cellSpecs) {
        return (cellSpecs || []).some(([line]) => this.model.isRowActive(ROW_INDEX.otherDeco1Price, line));
    }

    /** Matrix sections; a section without a title is shown as plain rows (e.g. a total). */
    sections(defs, cellSpecs, labels = {}) {
        return defs.map((s) => ({
            key: s.key,
            title: s.title,
            collapsible: !!s.title,
            expanded: s.key === 's-deco' ? this.decorationOn(cellSpecs) : !!s.expanded,
            rows: s.rowKeys
                // decoration rows (Printing ... Other Decoration 2 Price) stay hidden until a line has a Decoration Type
                .filter((k) => !ROW_INDEX[k].requires || cellSpecs.some(([line]) => this.model.isRowActive(ROW_INDEX[k], line)))
                .map((k) => this.matrixRow(k, k, cellSpecs, labels[k]))
        }));
    }

    /** Matrix row for c/pgpParameterMatrix; cellSpecs = [[line, columnKey], ...]. */
    matrixRow(rowKey, key, cellSpecs, label) {
        const row = ROW_INDEX[rowKey];
        return {
            key,
            label: label || row.label,
            hint: row.hint,
            source: row.source,
            help: row.help,
            isTotal: TOTAL_ROWS.has(rowKey),
            isGrand: GRAND_ROWS.has(rowKey),
            highlight: HIGHLIGHT_ROWS.has(rowKey),
            cells: cellSpecs.map(([line, columnKey]) => {
                const cell = this.model.cell(row, line, columnKey);
                // a line without a Decoration Type shows nothing in decoration rows that other lines need
                return row.requires && !this.model.isRowActive(row, line) ? { ...cell, blank: true } : cell;
            })
        };
    }

    /** "Last synced from SAP: <date, time>" from Last_SAP_Sync__c; a fallback text until that field exists. */
    syncText(line) {
        const m = this.model;
        const synced = this.isSynced(line);
        if (m.isAvailable(LINE, SAP_SYNC_FIELD)) {
            const stamp = getPath(line, SAP_SYNC_FIELD);
            if (stamp) {
                return `Last synced from SAP: ${m.format(stamp, 'datetime')}.`;
            }
            return synced ? 'SAP prices present; sync time not recorded.' : 'Never synced from SAP.';
        }
        return synced
            ? 'SAP prices received (sync time is shown once the "Last SAP Sync" field is created).'
            : 'SAP has not returned prices for this product yet.';
    }

    /** Short form for column headers (wireframe: "Last: 19-Feb 10:24 AM" / "Never synced"). */
    syncShort(line) {
        const m = this.model;
        const stamp = m.isAvailable(LINE, SAP_SYNC_FIELD) ? getPath(line, SAP_SYNC_FIELD) : null;
        if (stamp) {
            return `Last: ${m.format(stamp, 'datetime')}`;
        }
        return this.isSynced(line) ? 'SAP synced' : 'Not synced';
    }

    /** Column header version: 'Synced 12 Oct' / 'SAP synced' / 'Not synced'. */
    syncTiny(line) {
        const m = this.model;
        const stamp = m.isAvailable(LINE, SAP_SYNC_FIELD) ? getPath(line, SAP_SYNC_FIELD) : null;
        if (stamp) {
            const d = new Date(stamp);
            return isNaN(d) ? 'Synced' : `Synced ${d.toLocaleDateString('en-GB', { day: 'numeric', month: 'short' })}`;
        }
        return this.isSynced(line) ? 'SAP synced' : 'Not synced';
    }

    isSynced(line) {
        return ['Standard_Price_1000_Pcs__c', 'Base_Price_PGL__c'].some((f) => {
            const v = getPath(line, f);
            return v !== null && v !== undefined;
        });
    }

    lineName(line) {
        return getPath(line, 'Product2.Name') || 'Product';
    }

    lineById(lineId) {
        return this.model ? this.model.lines.find((l) => l.Id === lineId) : undefined;
    }

    /** Edits apply to that line only (no copying to other lines of the product). */
    handleMatrixChange(event) {
        const { rowKey, columnKey, value } = event.detail;
        const line = this.lineById(columnKey);
        if (line) {
            this.model.setRowValue(ROW_INDEX[rowKey], line, value, { shareTiers: false });
            this.refreshView();
        }
    }

    handleMatrixAction(event) {
        const { columnKey, action } = event.detail;
        if (action === 'sync') {
            this.openSapPricing(columnKey);
        }
    }

    // ================================================================== SAP

    /** Calls SAP for the whole quote (the integration prices all lines in one request). */
    async runSapSync() {
        this.setBusy(true, 'Fetching prices from SAP...');
        try {
            const result = await fetchQuotePrice({ quoteId: this._recordId });
            const message = (result && result.message) || '';
            const ok = !/error|failure/i.test(message);
            this.toast(ok ? 'Success' : 'SAP Pricing', message || 'SAP pricing completed.', ok ? 'success' : 'warning');
        } catch (e) {
            this.toast('SAP Pricing Failed', reduceError(e), 'error');
        } finally {
            this.setBusy(false);
        }
        await this.load();
    }

    handleSyncAll() {
        this.runSapSync();
    }

    /** Min/Max for one SAP_POPUP_ROWS `cond` (handles combined codes like "ZADF/ZRFC", "ZPAC/ZPAL"). */
    condMinMax(condStr, byCond) {
        if (!condStr || !byCond) {
            return null;
        }
        let min = 0;
        let max = 0;
        let found = false;
        condStr.split('/').forEach((c) => {
            const v = byCond[c.trim()];
            if (v) {
                found = true;
                min += Number(v.min) || 0;
                max += Number(v.max) || 0;
            }
        });
        return found ? { min, max } : null;
    }

    /**
     * SAP Pricing popup for one quote line. Fetches the SAP Min/Max band LIVE (nothing is stored);
     * only the rep's "Your Price" is saved, to the existing line/pricing fields on Apply.
     */
    async openSapPricing(lineId) {
        const line = this.lineById(lineId);
        if (!line) {
            return;
        }
        const m = this.model;
        const productName = this.lineName(line);
        const material = getPath(line, 'Product2.ProductCode');

        // live SAP Min/Max (no storage)
        let mm = { conditions: {}, standard: null, currency: null, status: '', ok: false };
        this.setBusy(true, 'Fetching SAP Min / Max...');
        try {
            mm = await getMaterialMinMax({ quoteId: this._recordId, material });
        } catch (e) {
            mm = { conditions: {}, status: reduceError(e), ok: false };
        } finally {
            this.setBusy(false);
        }
        const byCond = (mm && mm.conditions) || {};
        const standard = mm && mm.standard != null ? Number(mm.standard) : null;

        const result = await PgpSapPricingModal.open({
            size: 'large',
            description: 'SAP pricing options',
            productName,
            customerName: getPath(m.quote, 'Account.Name'),
            quantity: m.lineNumber(line, 'Quantity'),
            currencyCode: (mm && mm.currency) || m.currencyCode,
            locale: LOCALE,
            readOnly: this.isLocked,
            syncStatus: (mm && mm.status) || '',
            synced: !!(mm && mm.ok),
            rows: SAP_POPUP_ROWS.map((p) => {
                const row = ROW_INDEX[p.key];
                const active = m.isRowActive(row, line);
                const band = this.condMinMax(p.cond, byCond);
                return {
                    key: p.key,
                    label: p.label,
                    source: row.source,
                    help: p.help || row.help, // names the SAP condition + where Your Price is stored
                    stdValue: p.cond === 'ZBPR' ? standard : null, // standard price is the base-price only
                    minValue: band ? band.min : null,
                    maxValue: band ? band.max : null,
                    yourValue: active ? toNumber(m.value(row, line)) : null,
                    editable: m.isRowEditable(row, line),
                    pending: !m.rowAvailable(row),
                    lockedReason: active ? undefined : `Enabled when ${row.requires.label}`
                };
            })
        });
        if (!result) {
            return;
        }
        Object.entries(result.values || {}).forEach(([key, value]) => {
            m.setRowValue(ROW_INDEX[key], line, value, { shareTiers: false });
        });
        this.refreshView();
        this.toast('Price applied', `Prices updated for ${productName}. Click Save to keep them.`, 'info');
    }
    // ================================================================== save / submit

    async save({ silent = false } = {}) {
        // Saving from a pricing screen records the quote's pricing method (one value per quote).
        const method = PRICING_METHODS[this.screen];
        if (method && this.model.quoteValue(PRICING_METHOD_FIELD) !== method) {
            this.model.setQuoteFieldBySystem(PRICING_METHOD_FIELD, method);
        }
        if (!this.model.isDirty) {
            return true;
        }
        // MOQ columns are saved as records only when their quantities are valid.
        for (const line of this.model.lines) {
            if (this.model.moqDirty.has(line.Id)) {
                const errors = this.moqQtyErrors(this.gridOf(line)).filter((e) => !!e);
                if (errors.length) {
                    this.toast('Check the MOQ quantities', `${this.lineName(line)}: ${errors.join(' ')}`, 'error');
                    return false;
                }
            }
        }
        this.setBusy(true, 'Saving...');
        try {
            const pricing = this.model.pricingPayload((line, grid, key, index) => this.moqCellForSave(line, grid, key, index));
            await saveConfigurationWithPricing({
                quoteId: this._recordId,
                ...this.model.savePayload,
                pricingJson: pricing ? JSON.stringify(pricing) : null
            });
            this.model.clearDrafts();
            if (!silent) {
                this.toast('Saved', 'Quote configuration saved.', 'success');
            }
            notifyRecordUpdateAvailable([{ recordId: this._recordId }]);
            await this.load();
            return true;
        } catch (e) {
            this.toast('Save failed', reduceError(e), 'error');
            return false;
        } finally {
            this.setBusy(false);
        }
    }

    handleSave() {
        this.save();
    }

    /**
     * Submit Quote (21-Oct-2026): asks for the approver (no comments box), saves, moves the quote to
     * "Approval required" and submits it to the approval process - the standard Submit for Approval,
     * done from this screen. Nothing is saved on the quote's status if the submission is refused.
     */
    async handleSubmit() {
        let approvers;
        try {
            approvers = await getQuoteApprovers({ quoteId: this._recordId });
        } catch (e) {
            approvers = { found: false, message: reduceError(e) };
        }
        const choice = await PgpSubmitApprovalModal.open({
            size: 'medium',
            label: 'Submit quote for approval',
            quoteName: this.summary.name,
            recordId: this._recordId,
            approvers
        });
        if (!choice) {
            return;
        }
        if (!(await this.save({ silent: true }))) {
            return;
        }
        if (choice.action === 'later') {
            // saved only - the quote stays Draft and can be submitted later (21-Oct-2026)
            this.toast('Saved', 'Quote saved as Draft. Submit it for approval later from Configure Quote.', 'success');
            this.handleBackToQuote();
            return;
        }
        this.setBusy(true, 'Submitting for approval...');
        try {
            const status = await submitForApproval({ quoteId: this._recordId });
            notifyRecordUpdateAvailable([{ recordId: this._recordId }]);
            this.toast('Quote submitted', `Sent for approval (status: ${status}). The approvers get an email with Approve / Reject buttons.`, 'success');
            this.handleBackToQuote();
        } catch (e) {
            this.toast('Submit failed', reduceError(e), 'error');
        } finally {
            this.setBusy(false);
        }
    }
    // ================================================================== screen 4 - MOQ (hybrid: MOQ 1..n on one line)

    get currentLine() {
        const lines = this.model ? this.model.lines : [];
        return lines.length ? lines[Math.min(this.moqIndex, lines.length - 1)] : undefined;
    }

    gridOf(line) {
        return this.model.moqGrid(line, { defaultCount: DEFAULT_MOQ_COUNT, step: this.model.moqStep });
    }

    /** Value saved to an MOQ record: the cell value, or blank for decoration rows while Decoration Type is --None--. */
    moqCellForSave(line, grid, key, index) {
        const def = MOQ_GRID_ROWS.find((g) => g.key === key);
        if (def && def.deco && !this.model.isRowActive(this.model.moqRow(ROW_INDEX.printing), line)) {
            return null;
        }
        return this.moqCellValue(line, grid, key, index);
    }

    /** Standard / Budgeted column value of a price component (0 while its decoration rule is off). */
    stdValue(line, key) {
        // decoration prices have no Standard value on the MOQ screen (the MOQ records hold them)
        return this.model.effectiveNumber(this.model.moqRow(ROW_INDEX[key]), line) || 0;
    }

    /** MOQ cell: the rep's value, else Standard x (1 + Increase % of that MOQ). MOQ 1 has no increase. */
    moqCellValue(line, grid, key, index) {
        const moq = grid.moqs[index];
        if (toNumber(moq.qty) === null) {
            return null; // blank MOQ column (MOQ 2-4 until a quantity is entered)
        }
        const typed = moq.values ? moq.values[key] : undefined;
        if (typed !== undefined && typed !== null) {
            return typed;
        }
        const factor = index === 0 ? 1 : 1 + (toNumber(moq.inc) || 0) / 100;
        return round2(this.stdValue(line, key) * factor);
    }

    /**
     * Validation of the MOQ quantities: MOQ 1 is required; MOQ 2-4 may stay blank but are filled
     * in order (no gaps); every quantity is a whole number above 0 and more than the previous one.
     */
    moqQtyErrors(grid) {
        const step = this.model.moqStep;
        const fmt = (n) => this.model.format(n, 'number');
        return grid.moqs.map((moq, i) => {
            const q = toNumber(moq.qty);
            if (q === null) {
                if (i === 0) {
                    return 'MOQ 1 is required.';
                }
                const laterFilled = grid.moqs.slice(i + 1).some((later) => toNumber(later.qty) !== null);
                return laterFilled ? `Fill MOQ ${i + 1} before MOQ ${i + 2}.` : '';
            }
            // MOM 14-Oct-2026: any whole number of pieces (no longer multiples of 1,000)
            if (q <= 0 || q % 1 !== 0) {
                return `MOQ ${i + 1} must be a whole number of pieces above 0.`;
            }
            const prev = i > 0 ? toNumber(grid.moqs[i - 1].qty) : null;
            if (prev && q <= prev) {
                return `MOQ ${i + 1} must be more than MOQ ${i} (${fmt(prev)}).`;
            }
            return '';
        });
    }

    /** True when the MOQ column has a quantity (blank columns have no record and no prices). */
    isMoqFilled(grid, index) {
        return !!grid.moqs[index] && toNumber(grid.moqs[index].qty) !== null;
    }

    buildMoqView() {
        const m = this.model;
        const lines = m.lines;
        if (!lines.length) {
            this.moq = {};
            return;
        }
        const index = Math.min(this.moqIndex, lines.length - 1);
        const line = lines[index];
        const grid = this.gridOf(line);
        const decoOn = m.isRowActive(m.moqRow(ROW_INDEX.printing), line);
        const gridEditable = !m.isLocked;
        const fmtCur = (v) => m.format(v, 'currency');
        const cellSpecs = [[line, line.Id]];
        const n = grid.moqs.length;

        // grid rows
        const comps = MOQ_GRID_ROWS.filter((g) => g.type === 'comp');
        const BLANK_TITLE = 'Enter the MOQ quantity in the column header first';
        const filled = grid.moqs.map((moq, i) => this.isMoqFilled(grid, i));
        const colTotals = grid.moqs.map((moq, i) => (filled[i]
            ? comps.reduce((sum, g) => sum + (g.deco && !decoOn ? 0 : this.moqCellValue(line, grid, g.key, i)), 0)
            : null));
        let stdTotal = 0;
        let refTotal = 0;
        let hasRef = false;
        const rows = [{
            key: 'inc',
            type: 'inc',
            label: 'Increase %',
            hint: '(over MOQ 1)',
            refLabel: '—',
            cells: grid.moqs.map((moq, i) => {
                if (i === 0 || !filled[i]) {
                    return { index: i, readOnly: true, display: '—', title: i === 0 ? undefined : BLANK_TITLE };
                }
                return { index: i, readOnly: !gridEditable, value: moq.inc, display: `${toNumber(moq.inc) || 0}%` };
            })
        }];
        MOQ_GRID_ROWS.forEach((g) => {
            if (g.deco && !decoOn) {
                return; // hidden until a Decoration Type is chosen (totals count them as 0)
            }
            const locked = g.deco && !decoOn;
            if (g.type === 'span') {
                const row = ROW_INDEX[g.key];
                rows.push({ key: g.key, type: 'span', label: g.label, hint: g.hint, highlight: HIGHLIGHT_ROWS.has(g.key), cell: m.cell(m.moqRow(row), line, g.key) });
            } else if (g.type === 'qty') {
                rows.push({
                    key: g.key, type: 'qty', label: g.label, hint: g.hint, refLabel: '—',
                    cells: grid.moqs.map((moq, i) => {
                        if (!filled[i]) {
                            return { index: i, readOnly: true, display: '—', title: BLANK_TITLE };
                        }
                        const v = moq.glassQty !== undefined && moq.glassQty !== null ? moq.glassQty : moq.qty;
                        return { index: i, value: v, display: m.format(v, 'number'), readOnly: locked || !gridEditable, title: locked ? 'Enabled when a Decoration Type is selected' : undefined };
                    })
                });
            } else if (g.type === 'comp') {
                const row = ROW_INDEX[g.key];
                const std = this.stdValue(line, g.key);
                const ref = g.ref && m.isAvailable(LINE, g.ref) ? toNumber(getPath(line, g.ref)) : null;
                if (!locked) {
                    stdTotal += std;
                    if (ref !== null) {
                        refTotal += ref;
                        hasRef = true;
                    }
                }
                rows.push({
                    key: g.key, type: 'comp', label: g.label, hint: g.hint,
                    // decoration prices: no Standard column on the MOQ screen (shown as —)
                    std: row.scope === 'pricing' ? null : m.cell(row, line, g.key),
                    refLabel: ref === null ? '—' : fmtCur(ref),
                    cells: grid.moqs.map((moq, i) => {
                        if (!filled[i]) {
                            return { index: i, value: null, display: '—', readOnly: true, title: BLANK_TITLE };
                        }
                        const v = locked ? 0 : this.moqCellValue(line, grid, g.key, i);
                        return {
                            index: i,
                            value: v,
                            currencySymbol: m.currencySymbol, // price boxes show the currency (21-Oct-2026)
                            display: fmtCur(v),
                            readOnly: locked || !gridEditable,
                            title: locked ? 'Enabled when a Decoration Type is selected' : undefined
                        };
                    })
                });
            } else if (g.type === 'total') {
                rows.push({
                    key: g.key, type: 'total', label: g.label,
                    stdLabel: fmtCur(stdTotal),
                    refLabel: hasRef ? fmtCur(refTotal) : '—',
                    cells: colTotals.map((t, i) => ({ index: i, display: t === null ? '—' : fmtCur(t) }))
                });
            }
        });

        const qtyErrors = this.moqQtyErrors(grid);
        const selected = grid.selected !== null && grid.selected !== undefined && grid.selected < n && filled[grid.selected] ? grid.selected : null;
        const selectedTotal = selected === null ? stdTotal : colTotals[selected];
        // tax + import tariff for the customer country (28-Oct-2026)
        const tax = this.stdValue(line, 'taxPct') + this.stdValue(line, 'tariffPct');
        const gridPending = !m.moqSavable;

        // help (i) on every grid row - same texts as the other screens
        rows.forEach((r) => {
            r.help = (ROW_INDEX[r.key] && ROW_INDEX[r.key].help) || GRID_HELP[r.key];
        });
        this.moq = {
            index,
            lineId: line.Id,
            steps: lines.map((l) => ({ label: this.lineName(l) })),
            stepCount: `${index + 1} of ${lines.length}`,
            productName: this.lineName(line),
            productInfo: this.productInfo(line, [{ key: 'currency', label: 'Currency', value: orDash(m.currencyCode) }]),
            stepNumber: index + 1,
            syncLabel: this.syncShort(line),
            syncClass: this.isSynced(line) ? 'pb-st ok' : 'pb-st',
            isFirst: index === 0,
            nextLabel: index === lines.length - 1 ? 'Save Draft & Finish' : 'Save Draft & Next Product',
            columns: [this.lineColumn(line, index + 1)],
            infoSections: this.sections(MOQ_INFO_SECTIONS, cellSpecs),
            termsSections: this.sections(MOQ_TERMS_SECTIONS, cellSpecs, MOQ_LABELS),
            grid: {
                step: m.moqStep,
                readOnly: !gridEditable,
                canAdd: false, // fixed MOQ 1-4 (the maximum); MOQ 2-4 stay blank until a quantity is entered
                error: qtyErrors.filter((e) => !!e).join(' '),
                note: gridPending
                    ? 'MOQ values are kept for this session only until the Quote Line Pricing object (Quote_Line_Pricing__c) is available to you; Standard column values save to the line.'
                    : '',
                columns: grid.moqs.map((moq, i) => ({
                    index: i,
                    label: `MOQ ${i + 1}`,
                    qty: moq.qty,
                    qtyError: qtyErrors[i],
                    selected: selected === i,
                    canSelect: gridEditable && filled[i],
                    canRemove: false
                })),
                rows
            },
            totals: [
                { key: 'product', label: 'Product', value: this.lineName(line) },
                { key: 'moq', label: 'Selected MOQ', value: selected === null ? '—' : m.format(grid.moqs[selected].qty, 'number') },
                { key: 'per1000', label: 'Total Price', value: fmtCur(selectedTotal) },
                { key: 'grand', label: 'Total for Selected MOQ', value: fmtCur(selectedTotal * (1 + tax / 100)), grand: true }
            ],
            summary: lines.map((l, i) => {
                const g = this.gridOf(l);
                const sel = g.selected !== null && g.selected !== undefined && g.selected < g.moqs.length ? g.selected : null;
                let status = { label: 'Pending', cls: 'badge badge-na' };
                if (i === index) {
                    status = { label: 'In Progress', cls: 'badge badge-wait' };
                } else if (sel !== null) {
                    status = { label: 'Done', cls: 'badge badge-ok' };
                }
                const lineDeco = m.isRowActive(m.moqRow(ROW_INDEX.printing), l);
                const total = sel === null ? null : MOQ_GRID_ROWS.filter((r) => r.type === 'comp')
                    .reduce((s, r) => s + (r.deco && !lineDeco ? 0 : this.moqCellValue(l, g, r.key, sel)), 0);
                return {
                    key: l.Id,
                    name: this.lineName(l),
                    rowClass: i === index ? 'current' : '',
                    decoration: orDash(m.value(m.moqRow(ROW_INDEX.decorationType), l)),
                    moq: sel === null ? '—' : `MOQ ${sel + 1}`,
                    total: total === null ? '—' : fmtCur(total),
                    qty: sel === null ? '—' : m.format(g.moqs[sel].qty, 'number'),
                    statusLabel: status.label,
                    statusClass: status.cls
                };
            })
        };
    }

    /** Applies a change to the current line's MOQ grid and refreshes. */
    updateGrid(mutator) {
        const line = this.currentLine;
        if (!line) {
            return;
        }
        const grid = JSON.parse(JSON.stringify(this.gridOf(line)));
        mutator(grid, line);
        this.model.setMoqGrid(line, grid);
        this.refreshView();
    }

    /** Selected MOQ quantity becomes the line's Quantity (the order quantity). */
    syncSelectedQty(grid, line) {
        if (grid.selected !== null && grid.selected !== undefined && grid.moqs[grid.selected]) {
            this.model.setRowValue(ROW_INDEX.moq, line, grid.moqs[grid.selected].qty);
        }
    }

    /** MOQ quantity typed in a column header. Clearing MOQ 2-4 blanks that column again (no record on save). */
    handleMoqQty(event) {
        const { index, value } = event.detail;
        this.updateGrid((grid, line) => {
            const moq = grid.moqs[index];
            moq.qty = value === '' || value === null ? null : toNumber(value);
            if (moq.qty === null && index > 0) {
                moq.inc = 0;
                moq.glassQty = null;
                moq.values = {};
                if (grid.selected === index) {
                    grid.selected = null;
                }
            } else if (grid.selected === index) {
                this.syncSelectedQty(grid, line);
            }
        });
    }

    handleMoqCell(event) {
        const { rowKey, index, value } = event.detail;
        const num = value === '' || value === null ? null : toNumber(value);
        this.updateGrid((grid) => {
            const moq = grid.moqs[index];
            if (rowKey === 'inc') {
                moq.inc = num || 0;
            } else if (rowKey === 'glassQty') {
                moq.glassQty = num;
            } else {
                moq.values = moq.values || {};
                if (num === null) {
                    delete moq.values[rowKey]; // empty = back to Standard x Increase %
                } else {
                    moq.values[rowKey] = num;
                }
            }
        });
    }

    /** Standard / Budgeted column and full-width rows write the line's own fields. */
    handleMoqRowChange(event) {
        const { rowKey, value } = event.detail;
        const line = this.currentLine;
        if (line && ROW_INDEX[rowKey]) {
            // pricing rows on the MOQ screen write the MOQ records, never the Product-Based record
            this.model.setRowValue(this.model.moqRow(ROW_INDEX[rowKey]), line, value, { shareTiers: false });
            this.refreshView();
        }
    }

    handleMoqSelect(event) {
        const { index } = event.detail;
        if (!this.isMoqFilled(this.gridOf(this.currentLine), index)) {
            return;
        }
        this.updateGrid((grid, line) => {
            grid.selected = index;
            this.syncSelectedQty(grid, line);
        });
    }

    handleStepClick(event) {
        this.moqIndex = event.detail.index;
        this.refreshView();
    }

    /** Previous product; on the first product it goes back to the selection screen (the Back button was removed 16-Oct-2026). */
    handlePrevious() {
        if (this.moqIndex > 0) {
            this.moqIndex -= 1;
            this.refreshView();
        } else {
            this.screen = 'sel';
        }
        this.scrollTop();
    }

    async handleSaveNext() {
        if (!(await this.save({ silent: true }))) {
            return;
        }
        if (this.moqIndex < this.model.lines.length - 1) {
            this.moqIndex += 1;
            this.refreshView();
            this.scrollTop();
            this.toast('Saved', 'Product saved. Moving to the next product.', 'success');
        } else {
            this.toast('Saved', 'All products configured.', 'success');
            // Finish returns to the Quote record (21-Oct-2026)
            this.handleBackToQuote();
        }
    }

    // ================================================================== utils

    setBusy(busy, text = '') {
        this.isBusy = busy;
        this.busyText = text;
    }

    toast(title, message, variant) {
        showToast(this, title, message, variant);
    }
}