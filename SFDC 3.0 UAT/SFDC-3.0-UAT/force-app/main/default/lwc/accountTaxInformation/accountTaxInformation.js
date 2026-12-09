import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import { RefreshEvent } from 'lightning/refresh';
import { getObjectInfo, getPicklistValues } from 'lightning/uiObjectInfoApi';
import TAX_INFO_OBJECT from '@salesforce/schema/Tax_Information__c';
import TAX_REG_STATUS_FIELD from '@salesforce/schema/Tax_Information__c.Tax_Reg_Status__c';
import getCategories from '@salesforce/apex/TaxInformationService.getCategories';
import getAccountTaxInformation from '@salesforce/apex/TaxInformationService.getAccountTaxInformation';
import saveAccountTaxInformation from '@salesforce/apex/TaxInformationService.saveAccountTaxInformation';

let rowKeySeq = 0;

/**
 * "Configure Tax Information" Account quick action.
 * User searches and selects a Country → all categories for that country appear as rows.
 * User fills in Tax Number Long and Tax Reg. Status for the ones they need.
 * On Save, only rows with a Tax Number Long value are saved; empty rows are ignored.
 * On reopen, existing saved values are pre-populated.
 */
export default class AccountTaxInformation extends LightningElement {
    rows = [];
    approvalPending = false;
    isLoading = false;
    isSaving = false;
    errorMessage;
    searchTerm = '';
    dropdownVisible = false;
    _initialFocusIgnored = false;

    _recordId;
    _categories = [];
    _categoryMap = {};
    _countryCategories = {};
    _countryNameMap = {};
    _allCountryOptions = [];
    _statusOptions = [];
    _savedRowMap = {};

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

    _defaultStatusOptions = [
        { label: 'PRA Private Entity Active', value: 'PRA' },
        { label: 'PRI Private Entity Inactive', value: 'PRI' },
        { label: 'PUA Public Entity Active', value: 'PUA' },
        { label: 'PUI Public Entity Inactive', value: 'PUI' },
        { label: 'NOR Not Registered', value: 'NOR' }
    ];

    @wire(getObjectInfo, { objectApiName: TAX_INFO_OBJECT })
    taxInfoObjectInfo;

    @wire(getPicklistValues, {
        recordTypeId: '$taxInfoObjectInfo.data.defaultRecordTypeId',
        fieldApiName: TAX_REG_STATUS_FIELD
    })
    wiredStatusPicklist({ data, error }) {
        if (data) {
            this._statusOptions = data.values.map((v) => ({ label: v.label, value: v.value }));
        } else if (error) {
            this._statusOptions = [...this._defaultStatusOptions];
        }
    }

    @wire(getCategories, { countryCode: '' })
    wiredCategories({ data, error }) {
        if (data) {
            this._categories = data;
            this._categoryMap = {};
            this._countryCategories = {};
            this._countryNameMap = {};
            const seen = new Set();
            const options = [];
            data.forEach((cat) => {
                this._categoryMap[cat.value] = cat;
                if (!this._countryCategories[cat.countryCode]) {
                    this._countryCategories[cat.countryCode] = [];
                }
                this._countryCategories[cat.countryCode].push(cat);
                if (cat.countryName && !this._countryNameMap[cat.countryCode]) {
                    this._countryNameMap[cat.countryCode] = cat.countryName;
                }
                if (!seen.has(cat.countryCode)) {
                    seen.add(cat.countryCode);
                    const name = cat.countryName || cat.countryCode;
                    options.push({ label: name + ' (' + cat.countryCode + ')', value: cat.countryCode });
                }
            });
            options.sort((a, b) => a.label.localeCompare(b.label));
            this._allCountryOptions = options;
            if (Object.keys(this._savedRowMap).length > 0) {
                this.buildRowsFromSaved();
            }
        } else if (error) {
            this.errorMessage = this.reduceError(error);
        }
    }

    get isBusy() {
        return this.isLoading || this.isSaving;
    }

    get hasRows() {
        return this.rows.length > 0;
    }

    get filledRowCount() {
        return this.rows.filter((r) => r.taxNumberLong).length;
    }

    get readOnly() {
        return this.approvalPending;
    }

    get addDisabled() {
        return this.isBusy || this.approvalPending;
    }

    get saveDisabled() {
        return this.isBusy || this.approvalPending;
    }

    get showEmpty() {
        return !this.hasRows && !this.isBusy;
    }

    get showDropdown() {
        return this.dropdownVisible;
    }

    get filteredCountryOptions() {
        if (!this.searchTerm) {
            return this._allCountryOptions;
        }
        const term = this.searchTerm.toLowerCase();
        return this._allCountryOptions.filter((opt) => opt.label.toLowerCase().includes(term));
    }

    get noCountryResults() {
        return this.filteredCountryOptions.length === 0;
    }

    get statusOptions() {
        return this._statusOptions.length > 0 ? this._statusOptions : this._defaultStatusOptions;
    }

    get displayRows() {
        return this.rows.map((row, index) => ({
            ...row,
            rowNumber: index + 1,
            inputDisabled: this.readOnly,
            rowClass: row.taxNumberLong ? 'filled-row' : ''
        }));
    }

    async load() {
        this.isLoading = true;
        this.errorMessage = null;
        try {
            const data = await getAccountTaxInformation({ accountId: this.recordId });
            this.approvalPending = data.approvalPending;
            this._savedRowMap = {};
            data.rows.forEach((row) => {
                this._savedRowMap[row.category] = row;
            });
            this.buildRowsFromSaved();
        } catch (error) {
            this.errorMessage = this.reduceError(error);
        } finally {
            this.isLoading = false;
        }
    }

    buildRowsFromSaved() {
        const countriesWithData = new Set();
        Object.values(this._savedRowMap).forEach((row) => {
            if (row.countryCode) {
                countriesWithData.add(row.countryCode);
            }
        });
        const newRows = [];
        countriesWithData.forEach((cc) => {
            this.addCountryRows(cc, newRows);
        });
        this.rows = newRows;
    }

    addCountryRows(countryCode, targetRows) {
        const countryCats = this._countryCategories[countryCode] || [];
        const existingCategories = new Set(targetRows.map((r) => r.category));
        countryCats.forEach((cat) => {
            if (existingCategories.has(cat.value)) {
                return;
            }
            const saved = this._savedRowMap[cat.value];
            targetRows.push({
                key: `ti-${++rowKeySeq}`,
                id: saved ? saved.id : null,
                category: cat.value,
                categoryName: cat.fullName,
                taxNumberLong: saved ? saved.taxNumberLong : '',
                taxRegStatus: saved ? saved.taxRegStatus : '',
                countryCode: cat.countryCode
            });
        });
    }

    handleSearchChange(event) {
        this.searchTerm = event.detail.value || '';
        this.dropdownVisible = true;
    }

    handleSearchFocus() {
        if (!this._initialFocusIgnored) {
            this._initialFocusIgnored = true;
            return;
        }
        this.dropdownVisible = true;
    }

    handleSearchBlur() {
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(() => {
            this.dropdownVisible = false;
        }, 200);
    }

    handleCountrySelect(event) {
        const countryCode = event.currentTarget.dataset.value;
        if (!countryCode) {
            return;
        }
        const existing = this.rows.some((r) => r.countryCode === countryCode);
        if (existing) {
            this.errorMessage = 'Categories for this country are already shown.';
            this.searchTerm = '';
            this.dropdownVisible = false;
            return;
        }
        this.errorMessage = null;
        const newRows = [...this.rows];
        this.addCountryRows(countryCode, newRows);
        this.rows = newRows;
        this.searchTerm = '';
        this.dropdownVisible = false;
    }

    handleFieldChange(event) {
        const key = event.target.dataset.key;
        const field = event.target.dataset.field;
        const value = event.detail.value !== undefined ? event.detail.value : event.target.value;

        this.rows = this.rows.map((row) => {
            if (row.key !== key) {
                return row;
            }
            return { ...row, [field]: value };
        });
    }

    handleCancel() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    async handleSave() {
        this.errorMessage = null;

        const filledRows = this.rows.filter((r) => r.taxNumberLong && r.taxNumberLong.trim() !== '');

        const toSave = filledRows.map((row) => ({
            id: row.id,
            category: row.category,
            categoryName: row.categoryName,
            taxNumberLong: row.taxNumberLong,
            taxRegStatus: row.taxRegStatus,
            countryCode: row.countryCode
        }));

        this.isSaving = true;
        try {
            await saveAccountTaxInformation({ accountId: this.recordId, rows: toSave });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Tax Information saved',
                    message: `${toSave.length} row(s) saved.`,
                    variant: 'success'
                })
            );
            this.dispatchEvent(new RefreshEvent());
            this.dispatchEvent(new CloseActionScreenEvent());
        } catch (error) {
            this.errorMessage = this.reduceError(error);
        } finally {
            this.isSaving = false;
        }
    }

    reduceError(error) {
        return error?.body?.message || error?.message || 'Unexpected error.';
    }
}