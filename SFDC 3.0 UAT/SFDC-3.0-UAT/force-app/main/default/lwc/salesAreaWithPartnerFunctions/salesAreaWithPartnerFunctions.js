import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import { RefreshEvent } from 'lightning/refresh';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import { getObjectInfo, getPicklistValues } from 'lightning/uiObjectInfoApi';
import SALES_AREA_OBJECT from '@salesforce/schema/Sales_Area__c';
import PARTNER_FUNCTION_OBJECT from '@salesforce/schema/Partner_Function__c';
import PARTNER_FUNCTION_FIELD from '@salesforce/schema/Partner_Function__c.Partner_Function__c';
import SALES_AREA_ACCOUNT_FIELD from '@salesforce/schema/Sales_Area__c.Account__c';
import SALES_AREA_REAPPROVAL_FIELD from '@salesforce/schema/Sales_Area__c.Reapproval_Applies__c';
import SALES_AREA_APPROVAL_PENDING_FIELD from '@salesforce/schema/Sales_Area__c.Approval_Pending__c';
import ACCOUNT_PARENT_FIELD from '@salesforce/schema/Account.ParentId';
import getPartnerFunctions from '@salesforce/apex/SalesAreaPartnerFunctionController.getPartnerFunctions';
import saveSalesArea from '@salesforce/apex/SalesAreaPartnerFunctionController.saveSalesArea';
import SapIncoLocationPicker from 'c/sapIncoLocationPicker';

const ACCOUNT_KEY_PREFIX = '001';
const DEFAULT_DISTRIBUTION_CHANNEL = '01';

// India (1100 PGPGPL IN, 9100 Ansa Decoglass) and Europe (5100 PGP FR): an empty Shipping Condition is pre-filled with 01 (standard)
// when the Sales Org is picked; stays editable. Same rule as the Sales Area Before Save flow.
const STANDARD_SHIPPING_CONDITION = '01';
const STANDARD_SHIPPING_SALES_ORGS = new Set(['1100', '5100', '9100']);

// Partner Functions pre-filled on a new Sales Area (also created by the Sales Area After Save flow).
// SH/SP/BP/PY use the current Account; GC (Group Customer) uses its Parent Account and is skipped when there is none.
const DEFAULT_FUNCTIONS = ['SH', 'SP', 'BP', 'PY'];
const GROUP_CUSTOMER_FUNCTION = 'GC';

// SR - Sales Rep, SA - Sales Agent, A1 / CP - Contact person: the partner is a person (BP User), not an Account.
// Same list as the Business_Partner_Matches_Function validation rule.
const USER_FUNCTIONS = new Set(['SR', 'SA', 'A1', 'CP']);

// Same sections and order as the Sales Area Layout
const SECTIONS = [
    {
        label: 'Information',
        fields: [
            { name: 'Sales_Org__c', required: true },
            { name: 'Distribution_Channel__c', required: true },
            { name: 'Division__c', required: true }
        ]
    },
    {
        label: 'Order Information',
        fields: [
            { name: 'Sales_District__c' },
            { name: 'Customer_Group__c' },
            { name: 'Customer_Group1__c' },
            { name: 'Customer_Group2__c' },
            { name: 'Customer_Group3__c' },
            { name: 'Customer_Group4__c' },
            { name: 'Customer_Group5__c' },
            { name: 'Sales_Office__c' },
            { name: 'Sales_Group__c' },
            { name: 'Cust_Pricing_Procedure__c' },
            { name: 'Acct_Assignment_Group__c' },
            { name: 'CurrencyIsoCode' }
        ]
    },
    {
        label: 'Shipping Information',
        fields: [
            { name: 'Delivery_Priority__c' },
            { name: 'Order_Combination__c' },
            { name: 'Shipping_Condition__c', required: true },
            { name: 'Under_Tolerance__c' },
            { name: 'Delivering_Plant__c' },
            { name: 'Order_Probability__c' },
            { name: 'Over_Tolerance__c' }
        ]
    },
    {
        label: 'Billing Information',
        fields: [
            { name: 'Payment_Terms__c' },
            { name: 'Invoice_List_Schedule__c' },
            { name: 'Inco_Terms__c', required: true},
            { name: 'Incoterm_Location__c', required: true, readOnly: true },
            { name: 'Inco_Terms_Location_ID_1__c', required: true}
        ]
    },
    {
        label: 'Customer Texts',
        fields: [
            { name: 'Shipping_Instructions__c' },
            { name: 'Selection_for_Shipping__c' },
            { name: 'Shipping_Mark__c' },
            { name: 'Notify_Party__c' },
            { name: 'Marketing_Notes__c' },
            { name: 'Product_Proposal_Items__c' },
            { name: 'Additional_Terms__c' },
            { name: 'Printed_Doc_Notes_External__c' },
            { name: 'Header_Note_1__c' }
        ]
    }
];

let rowKeySeq = 0;

export default class SalesAreaWithPartnerFunctions extends LightningElement {
    @api objectApiName;

    // Create mode only: pre-fill Distribution Channel with Domestic (01); the user can still change it
    get sections() {
        if (this.isEditMode) {
            return SECTIONS;
        }
        return SECTIONS.map((section) => ({
            ...section,
            fields: section.fields.map((field) =>
                field.name === 'Distribution_Channel__c' ? { ...field, defaultValue: DEFAULT_DISTRIBUTION_CHANNEL } : field
            )
        }));
    }

    // Same Business Partner lookup rules as partnerFunctionModal: only accounts with a SAP code
    businessPartnerFilter = {
        criteria: [{ fieldPath: 'AccountNumber', operator: 'ne', value: null }]
    };
    businessPartnerDisplayInfo = {
        additionalFields: ['AccountNumber']
    };
    businessPartnerMatchingInfo = {
        primaryField: { fieldPath: 'Name' },
        additionalFields: [{ fieldPath: 'AccountNumber' }]
    };
    // Same rules as the BP_User__c lookup filter: active users with an Employee Number (sent to SAP)
    bpUserFilter = {
        criteria: [
            { fieldPath: 'IsActive', operator: 'eq', value: true },
            { fieldPath: 'EmployeeNumber', operator: 'ne', value: null }
        ]
    };
    bpUserDisplayInfo = {
        additionalFields: ['EmployeeNumber']
    };
    bpUserMatchingInfo = {
        primaryField: { fieldPath: 'Name' },
        additionalFields: [{ fieldPath: 'EmployeeNumber' }]
    };
    rows = [];
    deletedIds = [];
    functionOptions = [];
    accountId;
    salesAreaId;
    isLoading = false;
    isSaving = false;
    reapprovalApplies = false;
    approvalPending = false;
    errorMessage;
    defaultsBuilt = false;
    groupCustomerSkipped = false;

    _recordId;

    // Quick actions set recordId after construction, so mode is decided here
    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        this._recordId = value;
        if (!value) {
            return;
        }
        if (value.startsWith(ACCOUNT_KEY_PREFIX)) {
            this.accountId = value;
        } else {
            this.salesAreaId = value;
            this.loadPartnerFunctions();
        }
    }

    _parentId;

    // Parent Account when hosted by salesAreaModal (New button on the Account's Sales Areas related list)
    @api
    get parentId() {
        return this._parentId;
    }
    set parentId(value) {
        this._parentId = value;
        if (value) {
            this.accountId = value;
        }
    }

    get isEditMode() {
        return !!this.salesAreaId;
    }

    get title() {
        return this.isEditMode ? 'Edit Sales Area & Partner Functions' : 'New Sales Area';
    }

    // salesAreaModal shows the title in its own header, so the panel header is left empty there
    get panelHeader() {
        return this.parentId ? undefined : this.title;
    }

    get hasRows() {
        return this.rows.length > 0;
    }

    get partnerFunctionCount() {
        return this.rows.length;
    }

    get isBusy() {
        return this.isLoading || this.isSaving;
    }

    // Reapproval flag is optional so users without access to it still load the form
    @wire(getRecord, {
        recordId: '$salesAreaId',
        fields: [SALES_AREA_ACCOUNT_FIELD],
        optionalFields: [SALES_AREA_REAPPROVAL_FIELD, SALES_AREA_APPROVAL_PENDING_FIELD]
    })
    wiredSalesArea({ data }) {
        if (data) {
            this.accountId = getFieldValue(data, SALES_AREA_ACCOUNT_FIELD);
            this.reapprovalApplies = getFieldValue(data, SALES_AREA_REAPPROVAL_FIELD) === true;
            this.approvalPending = getFieldValue(data, SALES_AREA_APPROVAL_PENDING_FIELD) === true;
        }
    }

    // Create mode only: the Account's Parent Account is the Business Partner of the default GC row
    get newSalesAreaAccountId() {
        return this.isEditMode ? undefined : this.accountId;
    }

    @wire(getRecord, { recordId: '$newSalesAreaAccountId', fields: [ACCOUNT_PARENT_FIELD] })
    wiredAccount({ data, error }) {
        if (data) {
            this.buildDefaultRows(getFieldValue(data, ACCOUNT_PARENT_FIELD));
        } else if (error) {
            // Parent Account unreadable: still show the 4 defaults that use the current Account
            this.buildDefaultRows(null);
        }
    }

    // Pre-fills SH, SP, BP, PY (current Account) and GC (Parent Account) once; all rows stay editable/deletable
    buildDefaultRows(parentAccountId) {
        if (this.defaultsBuilt || this.isEditMode || !this.accountId) {
            return;
        }
        this.defaultsBuilt = true;
        const defaults = DEFAULT_FUNCTIONS.map((partnerFunction) => ({
            partnerFunction,
            businessPartnerId: this.accountId,
            isDefault: true
        }));
        if (parentAccountId) {
            defaults.push({ partnerFunction: GROUP_CUSTOMER_FUNCTION, businessPartnerId: parentAccountId, isDefault: true });
        }
        this.groupCustomerSkipped = !parentAccountId;
        this.rows = this.renumber([...defaults.map((row, index) => this.buildRow(row, index)), ...this.rows]);
    }

    get showGroupCustomerSkipped() {
        return !this.isEditMode && this.groupCustomerSkipped;
    }

    get showReapprovalWarning() {
        return this.isEditMode && this.reapprovalApplies && !this.approvalPending;
    }

    get showApprovalLock() {
        return this.isEditMode && this.approvalPending;
    }

    // Field access of the running user; read-only fields (e.g. Customer Texts for most profiles) are not sent on save
    @wire(getObjectInfo, { objectApiName: SALES_AREA_OBJECT })
    salesAreaInfo;

    @wire(getObjectInfo, { objectApiName: PARTNER_FUNCTION_OBJECT })
    partnerFunctionInfo;

    canWrite(fieldName) {
        const field = this.salesAreaInfo?.data?.fields?.[fieldName];
        if (!field) {
            return true;
        }
        return this.isEditMode ? field.updateable : field.createable;
    }

    @wire(getPicklistValues, {
        recordTypeId: '$partnerFunctionInfo.data.defaultRecordTypeId',
        fieldApiName: PARTNER_FUNCTION_FIELD
    })
    wiredFunctionValues({ data, error }) {
        if (data) {
            this.functionOptions = data.values.map((v) => ({ label: v.label, value: v.value }));
        } else if (error) {
            this.errorMessage = this.reduceError(error);
        }
    }

    async loadPartnerFunctions() {
        this.isLoading = true;
        try {
            const records = await getPartnerFunctions({ salesAreaId: this.salesAreaId });
            this.rows = records.map((pf, index) =>
                this.buildRow({
                    id: pf.Id,
                    partnerFunction: pf.Partner_Function__c,
                    businessPartnerId: pf.Business_Partner__c,
                    bpUserId: pf.BP_User__c
                }, index)
            );
        } catch (error) {
            this.errorMessage = this.reduceError(error);
        } finally {
            this.isLoading = false;
        }
    }

    buildRow({ id = null, partnerFunction = null, businessPartnerId = null, bpUserId = null, isDefault = false }, index) {
        return {
            key: `row-${++rowKeySeq}`,
            id,
            partnerFunction,
            businessPartnerId,
            bpUserId,
            isUserFunction: USER_FUNCTIONS.has(partnerFunction),
            isDefault,
            rowNumber: index + 1
        };
    }

    renumber(rows) {
        return rows.map((row, index) => ({ ...row, rowNumber: index + 1 }));
    }

    handleAddRow() {
        this.rows = [...this.rows, this.buildRow({ businessPartnerId: this.accountId }, this.rows.length)];
    }

    handleDeleteRow(event) {
        const key = event.currentTarget.dataset.key;
        const row = this.rows.find((r) => r.key === key);
        if (row?.id) {
            this.deletedIds = [...this.deletedIds, row.id];
        }
        this.rows = this.renumber(this.rows.filter((r) => r.key !== key));
    }

    // Switching between an Account function and a person function (SR/SA/A1/CP) swaps the lookup and clears the
    // value that no longer applies; going back to an Account function pre-fills the current Account like "Add" does
    handleFunctionChange(event) {
        const key = event.target.dataset.key;
        const partnerFunction = event.detail.value;
        const isUserFunction = USER_FUNCTIONS.has(partnerFunction);
        const row = this.rows.find((r) => r.key === key);
        const changes = { partnerFunction, isUserFunction };
        if (row && row.isUserFunction !== isUserFunction) {
            changes.businessPartnerId = isUserFunction ? null : row.businessPartnerId || this.accountId;
            changes.bpUserId = null;
        }
        this.updateRow(key, changes);
    }

    handlePartnerChange(event) {
        this.updateRow(event.target.dataset.key, { businessPartnerId: event.detail.recordId });
    }

    handleBpUserChange(event) {
        this.updateRow(event.target.dataset.key, { bpUserId: event.detail.recordId });
    }

    updateRow(key, changes) {
        this.rows = this.rows.map((r) => (r.key === key ? { ...r, ...changes } : r));
    }

    /**
     * Click on Inco Terms Location ID 1, in create (Account "Sales Area" button) and edit mode.
     * Opens sapIncoLocationPicker in select-only mode; the picked LOCNO / LOCDESC go into the form fields and are saved by Save as usual.
     * Cancel / Esc leaves both fields unchanged.
     * SapIncoLocationController only checks that an Id is passed (nothing is sent to SAP), so a new Sales Area passes the Account Id.
     */
    async handleIncoLocationClick(event) {
        const contextId = this.salesAreaId || this.accountId;
        if (event.currentTarget.dataset.field !== 'Inco_Terms_Location_ID_1__c' || !contextId || this.isBusy) {
            return;
        }
        const result = await SapIncoLocationPicker.open({
            recordId: contextId,
            selectOnly: true,
            size: 'large',
            label: 'Select Inco Terms Location from SAP'
        });
        if (!result || !result.locno) {
            return;
        }
        this.setInputFieldValue('Inco_Terms_Location_ID_1__c', result.locno);
        // Inco Terms Location is required: keep its current value when SAP sends no description (same rule as the picker)
        if (result.locdesc) {
            this.setInputFieldValue('Incoterm_Location__c', result.locdesc);
        }
    }

    // Sales Org picked: an empty Shipping Condition gets 01 for India / Europe; a value already there is never overwritten
    handleFieldChange(event) {
        if (event.target.dataset.field !== 'Sales_Org__c' || !STANDARD_SHIPPING_SALES_ORGS.has(event.detail.value)) {
            return;
        }
        const shippingCondition = this.template.querySelector('lightning-input-field[data-field="Shipping_Condition__c"]');
        if (shippingCondition && !shippingCondition.value) {
            shippingCondition.value = STANDARD_SHIPPING_CONDITION;
        }
    }

    setInputFieldValue(fieldName, value) {
        const field = this.template.querySelector(`lightning-input-field[data-field="${fieldName}"]`);
        if (field) {
            field.value = value;
        }
    }

    handleCancel() {
        this.closeForm(false);
    }

    // CloseActionScreenEvent closes the quick action; "saved" / "cancelled" (and the older "close") let a host
    // outside a quick action (salesAreaModal) close itself. Each host ignores the events it doesn't handle.
    closeForm(saved, recordId) {
        this.dispatchEvent(new CloseActionScreenEvent());
        this.dispatchEvent(new CustomEvent('close', { detail: { saved } }));
        if (saved) {
            this.dispatchEvent(new CustomEvent('saved', { detail: { recordId } }));
        } else {
            this.dispatchEvent(new CustomEvent('cancelled'));
        }
    }

    validate() {
        let valid = [...this.template.querySelectorAll('lightning-input-field')].reduce(
            (ok, field) => field.reportValidity() && ok,
            true
        );
        valid = [...this.template.querySelectorAll('lightning-combobox, lightning-record-picker, lightning-input')].reduce(
            (ok, input) => input.reportValidity() && ok,
            valid
        );
        if (!valid) {
            this.errorMessage = 'Please complete all required fields.';
            return false;
        }

        const seen = new Set();
        for (const row of this.rows) {
            const partnerId = row.isUserFunction ? row.bpUserId : row.businessPartnerId;
            const key = `${row.partnerFunction}|${partnerId}`;
            if (seen.has(key)) {
                const label = this.functionOptions.find((o) => o.value === row.partnerFunction)?.label || row.partnerFunction;
                const partnerLabel = row.isUserFunction ? 'BP User' : 'Business Partner';
                this.errorMessage = `Row ${row.rowNumber}: ${label} is already added for the same ${partnerLabel}.`;
                return false;
            }
            seen.add(key);
        }
        return true;
    }

    async handleSave() {
        this.errorMessage = null;
        if (!this.validate()) {
            return;
        }

        const salesArea = { sobjectType: 'Sales_Area__c', Account__c: this.accountId };
        if (this.salesAreaId) {
            salesArea.Id = this.salesAreaId;
        }
        this.template.querySelectorAll('lightning-input-field').forEach((field) => {
            if (!field.disabled && this.canWrite(field.fieldName)) {
                salesArea[field.fieldName] = field.value;
            }
        });

        const partnerFunctions = this.rows.map((row) => {
            const pf = {
                sobjectType: 'Partner_Function__c',
                Partner_Function__c: row.partnerFunction,
                // Only one lookup applies per function; the other is cleared (also on existing rows being switched)
                Business_Partner__c: row.isUserFunction ? null : row.businessPartnerId,
                BP_User__c: row.isUserFunction ? row.bpUserId : null
            };
            if (row.id) {
                pf.Id = row.id;
            }
            return pf;
        });

        this.isSaving = true;
        try {
            const savedId = await saveSalesArea({
                salesArea,
                partnerFunctions,
                deletedIds: this.deletedIds
            });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Success',
                    message: this.saveMessage(partnerFunctions.length),
                    variant: 'success'
                })
            );
            this.dispatchEvent(new RefreshEvent());
            this.closeForm(true, savedId);
        } catch (error) {
            this.errorMessage = this.reduceError(error);
        } finally {
            this.isSaving = false;
        }
    }

    // New: "Sales Area saved with default 5 Partner Functions" (+ N additional); Edit: total count as before
    saveMessage(total) {
        if (this.isEditMode) {
            return `Sales Area saved with ${total} Partner Function(s).`;
        }
        const defaults = this.rows.filter((row) => row.isDefault).length;
        const additional = total - defaults;
        let message = `Sales Area saved with default ${defaults} Partner Functions`;
        if (additional > 0) {
            message += ` + ${additional} additional`;
        }
        return `${message}.`;
    }

    reduceError(error) {
        return error?.body?.message || error?.message || 'Unexpected error while saving.';
    }
}