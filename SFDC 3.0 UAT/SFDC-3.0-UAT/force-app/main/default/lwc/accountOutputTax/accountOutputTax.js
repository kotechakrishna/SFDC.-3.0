import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import { RefreshEvent } from 'lightning/refresh';
import { getObjectInfo, getPicklistValues } from 'lightning/uiObjectInfoApi';
import OUTPUT_TAX_OBJECT from '@salesforce/schema/Output_Tax__c';
import TAX_CONDITION_TYPE_FIELD from '@salesforce/schema/Output_Tax__c.Tax_Condition_Type_Code__c';
import TAX_CLASSIFICATION_FIELD from '@salesforce/schema/Output_Tax__c.Tax_Classification_Code__c';
import getAccountOutputTax from '@salesforce/apex/SAPOutputTaxService.getAccountOutputTax';
import fetchOutputTax from '@salesforce/apex/SAPOutputTaxService.fetchOutputTax';
import saveAccountOutputTax from '@salesforce/apex/SAPOutputTaxService.saveAccountOutputTax';

let rowKeySeq = 0;

/**
 * "Configure Output Tax" Account quick action.
 * First open (nothing saved): fetches the Output Tax from SAP. Later opens: shows the saved rows, and
 * "Refresh from SAP" adds Tax Condition Types SAP returns that are not saved yet (saved rows are kept).
 * Every column comes from SAP and is read-only; the user only selects Tax Classification.
 */
export default class AccountOutputTax extends LightningElement {
    rows = [];
    customerCode;
    approvalPending = false;
    isLoading = false;
    isFetching = false;
    isSaving = false;
    errorMessage;
    sapError;
    infoMessage;

    _recordId;
    _conditionTypeData;
    _classificationData;

    // Quick actions set recordId after construction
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

    @wire(getObjectInfo, { objectApiName: OUTPUT_TAX_OBJECT })
    outputTaxInfo;

    @wire(getPicklistValues, {
        recordTypeId: '$outputTaxInfo.data.defaultRecordTypeId',
        fieldApiName: TAX_CONDITION_TYPE_FIELD
    })
    wiredConditionTypes({ data, error }) {
        if (data) {
            this._conditionTypeData = data;
            this.rows = [...this.rows];
        } else if (error) {
            this.errorMessage = this.reduceError(error);
        }
    }

    // Dependent picklist: Tax Classification Code is controlled by Tax Condition Type Code
    @wire(getPicklistValues, {
        recordTypeId: '$outputTaxInfo.data.defaultRecordTypeId',
        fieldApiName: TAX_CLASSIFICATION_FIELD
    })
    wiredClassifications({ data, error }) {
        if (data) {
            this._classificationData = data;
            this.rows = this.rows.map((row) => ({ ...row, classification: this.matchClassification(row) }));
        } else if (error) {
            this.errorMessage = this.reduceError(error);
        }
    }

    get isBusy() {
        return this.isLoading || this.isFetching || this.isSaving;
    }

    get hasRows() {
        return this.rows.length > 0;
    }

    get rowCount() {
        return this.rows.length;
    }

    get readOnly() {
        return this.approvalPending;
    }

    get refreshDisabled() {
        return this.isBusy || this.approvalPending;
    }

    get saveDisabled() {
        return this.isBusy || this.approvalPending || !this.rows.some((row) => this.isKnownType(row.conditionType));
    }

    get showEmpty() {
        return !this.hasRows && !this.isBusy;
    }

    // Error replaces the table when there is nothing to show
    get showSapErrorOnly() {
        return this.sapError && !this.hasRows;
    }

    get displayRows() {
        return this.rows.map((row, index) => {
            const known = this.isKnownType(row.conditionType);
            return {
                ...row,
                rowNumber: index + 1,
                options: this.classificationOptions(row.conditionType),
                notSetUp: !known,
                inputDisabled: !known || this.readOnly,
                rowClass: known ? '' : 'slds-theme_warning'
            };
        });
    }

    async load() {
        this.isLoading = true;
        this.errorMessage = null;
        try {
            const data = await getAccountOutputTax({ accountId: this.recordId });
            this.customerCode = data.customerCode;
            this.approvalPending = data.approvalPending;
            this.rows = data.rows.map((row) => this.buildRow(row));
            if (!this.hasRows && !this.approvalPending) {
                await this.fetchFromSap();
            }
        } catch (error) {
            this.errorMessage = this.reduceError(error);
        } finally {
            this.isLoading = false;
        }
    }

    handleRefresh() {
        this.fetchFromSap();
    }

    /**
     * Saved rows keep their Id and Tax Classification; their descriptions are updated from SAP.
     * New Country + Tax Condition Type combinations are added. Saved rows SAP no longer returns are kept.
     */
    async fetchFromSap() {
        this.isFetching = true;
        this.sapError = null;
        this.infoMessage = null;
        try {
            const result = await fetchOutputTax({ accountId: this.recordId });
            if (!result.success) {
                this.sapError = result.message || 'SAP did not return Output Tax data.';
                return;
            }
            const byKey = new Map(this.rows.map((row) => [this.rowKey(row), row]));
            let added = 0;
            result.rows.forEach((sapRow) => {
                const key = this.rowKey(sapRow);
                const existing = byKey.get(key);
                if (existing) {
                    byKey.set(key, {
                        ...existing,
                        customerCode: sapRow.customerCode || existing.customerCode,
                        countryDesc: sapRow.countryDesc || existing.countryDesc,
                        conditionTypeDesc: sapRow.conditionTypeDesc || existing.conditionTypeDesc
                    });
                } else {
                    byKey.set(key, this.buildRow({ ...sapRow, isNew: true }));
                    added++;
                }
            });
            this.rows = [...byKey.values()];
            this.infoMessage = added > 0
                ? `${added} new Tax Condition Type(s) received from SAP. Select their Tax Classification and click Save.`
                : 'No new Tax Condition Types in SAP.';
        } catch (error) {
            this.sapError = this.reduceError(error);
        } finally {
            this.isFetching = false;
        }
    }

    buildRow(values) {
        const row = { ...values, id: values.id || null, key: `tax-${++rowKeySeq}`, isNew: !!values.isNew };
        row.classification = this.matchClassification(row);
        return row;
    }

    rowKey(row) {
        return `${(row.countryCode || '').toUpperCase()}|${(row.conditionType || '').toUpperCase()}`;
    }

    isKnownType(conditionType) {
        const values = this._conditionTypeData?.values;
        if (!values) {
            return true; // picklist not loaded yet
        }
        return values.some((v) => v.value === conditionType);
    }

    classificationOptions(conditionType) {
        const data = this._classificationData;
        if (!data || !conditionType) {
            return [];
        }
        const controllerIndex = data.controllerValues[conditionType];
        if (controllerIndex === undefined) {
            return [];
        }
        return data.values
            .filter((v) => v.validFor.includes(controllerIndex))
            .map((v) => ({ label: v.label, value: v.value }));
    }

    // SAP sends the code only (e.g. "1"); use the matching picklist value ("1 - Liable for Taxes") for this condition type
    matchClassification(row) {
        const value = row.classification;
        if (!value || value.includes(' - ')) {
            return value || null;
        }
        const options = this.classificationOptions(row.conditionType);
        if (!options.length) {
            return value;
        }
        const match = options.find((o) => o.value === value || o.value.split('-')[0].trim() === value.trim());
        return match ? match.value : null;
    }

    handleClassificationChange(event) {
        const key = event.target.dataset.key;
        const value = event.detail.value;
        const dashIndex = value ? value.indexOf(' - ') : -1;
        const taxDesc = dashIndex !== -1 ? value.substring(dashIndex + 3) : value;
        this.rows = this.rows.map((row) => (row.key === key ? { ...row, classification: value, taxDesc } : row));
    }

    handleCancel() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    async handleSave() {
        this.errorMessage = null;
        const valid = [...this.template.querySelectorAll('lightning-combobox')].reduce(
            (ok, input) => (input.disabled ? ok : input.reportValidity() && ok),
            true
        );
        if (!valid) {
            this.errorMessage = 'Select a Tax Classification on every row.';
            return;
        }
        // Rows whose Tax Condition Type is not set up in Salesforce cannot be saved
        const toSave = this.rows
            .filter((row) => this.isKnownType(row.conditionType))
            .map((row) => ({
                id: row.id,
                customerCode: row.customerCode,
                countryCode: row.countryCode,
                countryDesc: row.countryDesc,
                conditionType: row.conditionType,
                conditionTypeDesc: row.conditionTypeDesc,
                classification: row.classification,
                taxDesc: row.taxDesc
            }));
        const skipped = this.rows.length - toSave.length;

        this.isSaving = true;
        try {
            await saveAccountOutputTax({ accountId: this.recordId, rows: toSave });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Output Tax saved',
                    message: skipped
                        ? `${toSave.length} row(s) saved. ${skipped} row(s) skipped: Tax Condition Type not set up in Salesforce.`
                        : `${toSave.length} row(s) saved.`,
                    variant: skipped ? 'warning' : 'success'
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