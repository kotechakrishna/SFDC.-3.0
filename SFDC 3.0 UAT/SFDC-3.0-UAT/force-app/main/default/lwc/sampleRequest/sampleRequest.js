/**
 * sampleRequest.js
 * Controller for the Sample Request LWC component.
 * Matches standard Salesforce form layout with 3 sections:
 * Sample Request Information, Shipping Address, Tracking Information.
 * Auto-populates Account/Opportunity based on parent context.
 * Address auto-population based on Address Type selection.
 */
import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { NavigationMixin } from 'lightning/navigation';

import getParentContext from '@salesforce/apex/SampleRequestController.getParentContext';
import getMaterialNumber from '@salesforce/apex/SampleRequestController.getMaterialNumber';
import getAccountAddress from '@salesforce/apex/SampleRequestController.getAccountAddress';
import getContactCorporateAddress from '@salesforce/apex/SampleRequestController.getContactCorporateAddress';
import getShipToAddress from '@salesforce/apex/SampleRequestController.getShipToAddress';
import submitSampleRequest from '@salesforce/apex/SampleRequestController.submitSampleRequest';
import getPicklistValues from '@salesforce/apex/SampleRequestController.getPicklistValues';
import getSampleManager from '@salesforce/apex/SampleRequestController.getSampleManager';
import getOpportunityProducts from '@salesforce/apex/SampleRequestController.getOpportunityProducts';
import getShipToAccountsForEntity from '@salesforce/apex/SampleRequestController.getShipToAccountsForEntity';
import searchContacts from '@salesforce/apex/SampleRequestController.searchContacts';
import getCountryNames from '@salesforce/apex/CountryMetadataController.getCountryNames';
import getRegionsForCountry from '@salesforce/apex/CountryMetadataController.getRegionsForCountry';
import USER_ID from '@salesforce/user/Id';


// Address type constants
const ADDRESS_TYPE_CORPORATE = 'Corporate Address';
const ADDRESS_TYPE_SHIP_TO = 'Ship To Address';
const ADDRESS_TYPE_OTHER = 'Other Address';

// Plant values allowed in the Sample Request form
const ALLOWED_PLANT_VALUES = new Set(['1130', '1120']);

const ADDRESS_TYPE_OPTIONS = [
    { label: 'Corporate Address', value: ADDRESS_TYPE_CORPORATE },
    { label: 'Ship To Address', value: ADDRESS_TYPE_SHIP_TO },
    { label: 'Other Address', value: ADDRESS_TYPE_OTHER }
];

const TOAST_SUCCESS = 'success';
const TOAST_ERROR = 'error';

export default class SampleRequest extends NavigationMixin(LightningElement) {
    // Variables - @api properties with setter to detect late assignment (Quick Actions)
    _recordId;
    _objectApiName;
    @api isOverride = false;
    _contextResolved = false;

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        this._recordId = value;
        if (value && this._objectApiName && !this._contextResolved) {
            this._resolveParentContext();
        }
    }

    @api
    get objectApiName() {
        return this._objectApiName;
    }
    set objectApiName(value) {
        this._objectApiName = value;
        if (value && this._recordId && !this._contextResolved) {
            this._resolveParentContext();
        }
    }

    // Variables - Section 1: Sample Request Information
    productId;
    materialNumber = '';
    quantity;
    contactId;
    sampleQuality = '';
    status = 'Draft';

    // Variables - Section 2: Shipping Address
    addressType = '';
    streetHouseNumber = '';
    street2 = '';
    street3 = '';
    supplementaryAddress = '';
    postalCode = '';
    city = '';
    country = '';
    region = '';

    // Variables - Section 3: Tracking Information
    plant = '';
    courierServiceProvider = '';
    trackingNumber = '';
    remarks = '';

    // Variables - Email notification
    additionalEmail = '';
    sampleManager = '';

    // Variables - context and state
    isLoading = false;
    accountId;
    accountName = '';
    opportunityName = '';
    countryOptions = [];
    regionOptions = [];
    plantOptions = [];
    courierOptions = [];
    sampleQualityOptions = [];
    statusOptions = [];

    // Variables - override mode
    selectedAccountId;
    selectedOpportunityId;

    // Variables - Requested By (editable User lookup, defaults to current user)
    requestedById = USER_ID;

    // Products on the current Opportunity's line items. null = not yet fetched.
    // When in Opportunity context, the Product field is a combobox populated from this list.
    // When in Account / standalone-no-opp context, this stays null and the picker is used instead.
    opportunityProducts = null;

    // Ship To Address support: list of Branch Accounts under the same Parent Entity that
    // qualify as Ship To (Partner_Function_Grouping__c in BP01/BP05). null = not yet fetched.
    shipToAccounts = null;
    selectedShipToAccountId = '';

    // Configuration for the Account/standalone Product record picker
    productDisplayConfig = {
        primaryField: 'Name',
        additionalFields: ['ProductCode']
    };

    productFilter = {
        criteria: [
            { fieldPath: 'IsActive', operator: 'eq', value: true }
        ]
    };

    // True whenever a Product field should be shown at all (always).
    // The template decides between a combobox (Opp context) and a record-picker (Account/standalone).
    get isOpportunityProductMode() {
        return this.isOpportunityContext || !!this.selectedOpportunityId;
    }

    // While the Opp's products are being fetched, we show a disabled placeholder instead of the combobox.
    get isOpportunityProductsReady() {
        return this.opportunityProducts !== null;
    }

    // Combobox options for Opportunity-restricted product selection.
    // Label format: "Product Name (ProductCode)" when code exists, else just the name.
    get opportunityProductOptions() {
        if (!Array.isArray(this.opportunityProducts)) {
            return [];
        }
        return this.opportunityProducts.map(p => ({
            label: p.productCode ? `${p.name} (${p.productCode})` : p.name,
            value: p.id
        }));
    }

    get hasOpportunityProducts() {
        return Array.isArray(this.opportunityProducts) && this.opportunityProducts.length > 0;
    }

    // Ship To address getters
    get isShipToMode() {
        return this.addressType === ADDRESS_TYPE_SHIP_TO;
    }

    get isShipToAccountsReady() {
        return this.shipToAccounts !== null;
    }

    get hasShipToAccounts() {
        return Array.isArray(this.shipToAccounts) && this.shipToAccounts.length > 0;
    }

    // Combobox options: "Branch Name (Entity) [Only Ship To]" when BP05
    get shipToAccountOptions() {
        if (!Array.isArray(this.shipToAccounts)) {
            return [];
        }
        return this.shipToAccounts.map(a => {
            let label = a.parentName ? `${a.name} (${a.parentName})` : a.name;
            if (a.partnerGrouping === 'BP05') {
                label += ' — Only Ship To';
            }
            return { label, value: a.id };
        });
    }

    get contactNoResultsMessage() {
        return this.selectedAccountId || this.accountId
            ? 'No contacts found for this account.'
            : 'No contacts found.';
    }

    // Contact search handler bound to lwcCustomLookup - searches direct, related + parent Entity contacts
    get contactSearchHandler() {
        return (searchTerm) => {
            const accId = this.selectedAccountId || this.accountId;
            return searchContacts({ searchTerm, accountId: accId });
        };
    }

    // Configuration for user record picker (Requested By)
    userDisplayConfig = {
        primaryField: 'Name',
        additionalFields: ['Email']
    };

    userMatchingConfig = {
        primaryField: { fieldPath: 'Name' },
        additionalFields: [{ fieldPath: 'Email' }]
    };

    // Getters
    get addressTypeOptions() {
        return ADDRESS_TYPE_OPTIONS;
    }

    get isOpportunityContext() {
        return this.objectApiName === 'Opportunity';
    }

    get isAccountContext() {
        return this.objectApiName === 'Account';
    }

    get hasParentContext() {
        return this.recordId && (this.isOpportunityContext || this.isAccountContext);
    }

    get isStandaloneOverride() {
        return this.isOverride && !this.hasParentContext;
    }

    get showOpportunityField() {
        return this.isOpportunityContext || this.isStandaloneOverride;
    }

    get opportunityFilter() {
        const accId = this.selectedAccountId || this.accountId;
        if (accId) {
            return {
                criteria: [
                    { fieldPath: 'AccountId', operator: 'eq', value: accId }
                ]
            };
        }
        return undefined;
    }

    // Wire - fetch country names
    @wire(getCountryNames)
    _wiredCountries({ data, error }) {
        if (data) {
            this.countryOptions = data.map(name => ({ label: name, value: name }));
        } else if (error) {
            this._showToast('Error', 'Failed to load countries', TOAST_ERROR);
        }
    }

    // Lifecycle hooks
    connectedCallback() {
        this._loadPicklistValues();
        this._hideUtilityBar();
    }

    disconnectedCallback() {
        this._showUtilityBar();
    }

    // Public methods - event handlers

    handleProductChange(event) {
        this.productId = event.detail.recordId;
        if (this.productId) {
            this._fetchMaterialNumber();
        } else {
            this.materialNumber = '';
        }
    }

    handleQuantityChange(event) {
        this.quantity = event.detail.value;
    }

    handleContactChange(event) {
        this.contactId = event.detail.value;
        // Re-populate shipping address if address type depends on contact/account context
        if (this.addressType === ADDRESS_TYPE_CORPORATE) {
            this._populateAddress();
        }
    }

    handleSampleQualityChange(event) {
        this.sampleQuality = event.detail.value;
    }

    handleAddressTypeChange(event) {
        this.addressType = event.detail.value;
        // Reset Ship To selection on any type change
        this.selectedShipToAccountId = '';
        if (this.addressType === ADDRESS_TYPE_SHIP_TO) {
            // Clear address fields; user must pick a Ship To account to populate them
            this._clearAddressFields();
            this._fetchShipToAccounts();
        } else {
            this.shipToAccounts = null;
            this._populateAddress();
        }
    }

    handleShipToAccountChange(event) {
        this.selectedShipToAccountId = event.detail.value;
        if (!this.selectedShipToAccountId) {
            this._clearAddressFields();
            return;
        }
        this._loadShipToAddress(this.selectedShipToAccountId);
    }

    _loadShipToAddress(accountId) {
        this.isLoading = true;
        getShipToAddress({ accountId })
            .then(result => { this._applyAddressData(result); })
            .catch(() => { this._showToast('Error', 'Failed to fetch ship to address', TOAST_ERROR); })
            .finally(() => { this.isLoading = false; });
    }

    handleFieldChange(event) {
        const field = event.target.dataset.field;
        this[field] = event.detail.value;
    }

    handleCountryChange(event) {
        this.country = event.detail.value;
        this.region = '';
        this.regionOptions = [];
        if (this.country) {
            this._fetchRegions();
        }
    }

    handleRegionChange(event) {
        this.region = event.detail.value;
    }

    handlePlantChange(event) {
        this.plant = event.detail.value;
        this._fetchSampleManager();
    }

    handleRequestedByChange(event) {
        this.requestedById = event.detail.recordId;
    }

    handleAccountSelection(event) {
        this.selectedAccountId = event.detail.recordId;
        this.accountId = this.selectedAccountId;
        this.selectedOpportunityId = null;
        this.contactId = null;
        const contactLookup = this.template.querySelector('c-lwc-custom-lookup');
        if (contactLookup) {
            contactLookup.clearSelection();
        }
        // Reset Ship To picker; refetch if currently in Ship To mode
        this.selectedShipToAccountId = '';
        this.shipToAccounts = null;
        if (this.addressType === ADDRESS_TYPE_SHIP_TO) {
            this._clearAddressFields();
            this._fetchShipToAccounts();
        } else if (this.addressType && this.addressType !== ADDRESS_TYPE_OTHER) {
            this._populateAddress();
        }
    }

    handleOpportunitySelection(event) {
        this.selectedOpportunityId = event.detail.recordId;
        // Reset product selection and refetch allowed products for the new Opp
        this.productId = null;
        this.materialNumber = '';
        this.opportunityProducts = null;
        if (this.selectedOpportunityId) {
            this._fetchOpportunityProducts(this.selectedOpportunityId);
        }
    }

    // Combobox handler for Opportunity-restricted product mode
    handleOpportunityProductChange(event) {
        this.productId = event.detail.value;
        if (this.productId) {
            this._fetchMaterialNumber();
        } else {
            this.materialNumber = '';
        }
    }

    handleCancel() {
        if (this.isOverride) {
            this._navigateBack();
        } else {
            this.dispatchEvent(new CloseActionScreenEvent());
        }
    }

    handleSaveAsDraft() {
        if (!this._validateForm()) {
            return;
        }
        this._createSampleRequest('Draft');
    }

    handleSendRequest() {
        if (!this._validateForm()) {
            return;
        }
        this._createSampleRequest('Requested');
    }

    // Private methods

    _loadPicklistValues() {
        getPicklistValues()
            .then(result => {
                if (result.plantValues) {
                    this.plantOptions = result.plantValues
                        .filter(v => ALLOWED_PLANT_VALUES.has(v.value))
                        .map(v => ({ label: v.label, value: v.value }));
                }
                if (result.courierValues) {
                    this.courierOptions = result.courierValues.map(v => ({ label: v.label, value: v.value }));
                }
                if (result.sampleQualityValues) {
                    this.sampleQualityOptions = result.sampleQualityValues.map(v => ({ label: v.label, value: v.value }));
                }
                if (result.statusValues) {
                    this.statusOptions = result.statusValues.map(v => ({ label: v.label, value: v.value }));
                }
            })
            .catch(() => {
                this._showToast('Error', 'Failed to load picklist values', TOAST_ERROR);
            });
    }

    _resolveParentContext() {
        if (!this._recordId || !this._objectApiName) {
            return;
        }

        if (this._objectApiName !== 'Opportunity' && this._objectApiName !== 'Account') {
            return;
        }

        this._contextResolved = true;
        this.isLoading = true;
        getParentContext({ recordId: this._recordId, objectApiName: this._objectApiName })
            .then(result => {
                if (result) {
                    this.accountId = result.accountId;
                    this.accountName = result.accountName ?? '';
                    this.opportunityName = result.opportunityName ?? '';
                    if (this.isOverride) {
                        this.selectedAccountId = result.accountId;
                        if (this.isOpportunityContext) {
                            this.selectedOpportunityId = this.recordId;
                        }
                    }
                    if (this.isOpportunityContext) {
                        this._fetchOpportunityProducts(this._recordId);
                    }
                }
            })
            .catch(() => {
                this._showToast('Error', 'Failed to resolve parent context', TOAST_ERROR);
            })
            .finally(() => {
                this.isLoading = false;
            });
    }

    _fetchOpportunityProducts(oppId) {
        if (!oppId) {
            this.opportunityProducts = null;
            return;
        }
        getOpportunityProducts({ opportunityId: oppId })
            .then(result => {
                this.opportunityProducts = result || [];
            })
            .catch(() => {
                this.opportunityProducts = [];
            });
    }

    _fetchMaterialNumber() {
        this.isLoading = true;
        getMaterialNumber({ productId: this.productId })
            .then(result => {
                this.materialNumber = result;
            })
            .catch(() => {
                this._showToast('Error', 'Failed to fetch material number', TOAST_ERROR);
            })
            .finally(() => {
                this.isLoading = false;
            });
    }

    _populateAddress() {
        if (this.addressType === ADDRESS_TYPE_OTHER) {
            this._clearAddressFields();
            return;
        }

        const accId = this.isOverride ? this.selectedAccountId : this.accountId;

        if (this.addressType === ADDRESS_TYPE_CORPORATE) {
            // Corporate Address uses the selected Contact's own "Corporate_*" custom fields.
            // If no Contact selected yet, fall back to the context Account's billing address.
            if (this.contactId) {
                this.isLoading = true;
                getContactCorporateAddress({ contactId: this.contactId })
                    .then(result => { this._applyAddressData(result); })
                    .catch(() => { this._showToast('Error', 'Failed to fetch corporate address', TOAST_ERROR); })
                    .finally(() => { this.isLoading = false; });
            } else if (accId) {
                this.isLoading = true;
                getAccountAddress({ accountId: accId })
                    .then(result => { this._applyAddressData(result); })
                    .catch(() => { this._showToast('Error', 'Failed to fetch corporate address', TOAST_ERROR); })
                    .finally(() => { this.isLoading = false; });
            } else {
                this._clearAddressFields();
            }
        }
        // Ship To Address is handled by handleShipToAccountChange after the user picks
        // a branch from the combobox - don't auto-populate here.
    }

    _fetchShipToAccounts() {
        const accId = this.isOverride ? this.selectedAccountId : this.accountId;
        if (!accId) {
            this.shipToAccounts = [];
            return;
        }
        this.shipToAccounts = null;
        getShipToAccountsForEntity({ accountId: accId })
            .then(result => {
                this.shipToAccounts = result || [];
                // Auto-select the first "Only Ship To" (BP05) branch and populate its address.
                // Apex orders BP05 before BP01, so the first match is the one to pick.
                const bp05 = this.shipToAccounts.find(a => a.partnerGrouping === 'BP05');
                if (bp05) {
                    this.selectedShipToAccountId = bp05.id;
                    this._loadShipToAddress(bp05.id);
                }
            })
            .catch(() => {
                this.shipToAccounts = [];
            });
    }

    _applyAddressData(addressMap) {
        if (!addressMap) {
            return;
        }
        this.streetHouseNumber = addressMap.street || '';
        this.street2 = addressMap.street2 || '';
        this.street3 = addressMap.street3 || '';
        this.supplementaryAddress = addressMap.supplementary || '';
        this.city = addressMap.city || '';
        this.postalCode = addressMap.postalCode || '';
        this.country = addressMap.country || '';
        const incomingRegion = addressMap.state || '';
        // Region must be assigned AFTER regionOptions arrive; otherwise lightning-combobox
        // evaluates the value against an empty options list and falls back to --None--.
        if (this.country) {
            this._fetchRegions().then(() => { this.region = incomingRegion; });
        } else {
            this.region = incomingRegion;
            this.regionOptions = [];
        }
    }

    _clearAddressFields() {
        this.streetHouseNumber = '';
        this.street2 = '';
        this.street3 = '';
        this.supplementaryAddress = '';
        this.postalCode = '';
        this.city = '';
        this.country = '';
        this.region = '';
        this.regionOptions = [];
    }

    _fetchRegions() {
        return getRegionsForCountry({ countryName: this.country })
            .then(result => {
                this.regionOptions = result.map(name => ({ label: name, value: name }));
            })
            .catch(() => {
                this.regionOptions = [];
            });
    }

    _fetchSampleManager() {
        if (!this.plant) {
            this.sampleManager = '';
            return;
        }
        getSampleManager({ plantValue: this.plant })
            .then(result => {
                this.sampleManager = result || '';
            })
            .catch(() => {
                this.sampleManager = '';
            });
    }

    _validateForm() {
        const allInputs = [
            ...this.template.querySelectorAll('lightning-input'),
            ...this.template.querySelectorAll('lightning-combobox'),
            ...this.template.querySelectorAll('lightning-textarea')
        ];

        let isValid = true;
        allInputs.forEach(input => {
            if (!input.reportValidity()) {
                isValid = false;
            }
        });

        if (this.isStandaloneOverride && !this.selectedAccountId) {
            this._showToast('Error', 'Please select an account', TOAST_ERROR);
            isValid = false;
        }

        if (!this.productId) {
            this._showToast('Error', 'Please select a product', TOAST_ERROR);
            isValid = false;
        }

        if (!this.quantity || this.quantity <= 0) {
            this._showToast('Error', 'Quantity must be greater than zero', TOAST_ERROR);
            isValid = false;
        }

        return isValid;
    }

    _createSampleRequest(statusValue) {
        this.isLoading = true;

        const requestData = {
            productId: this.productId,
            materialNumber: this.materialNumber,
            quantity: parseInt(this.quantity, 10),
            contactId: this.contactId,
            sampleQuality: this.sampleQuality,
            addressType: this.addressType,
            streetHouseNumber: this.streetHouseNumber,
            street2: this.street2,
            street3: this.street3,
            supplementaryAddress: this.supplementaryAddress,
            postalCode: this.postalCode,
            city: this.city,
            country: this.country,
            region: this.region,
            plant: this.plant,
            remarks: this.remarks,
            additionalEmail: this.additionalEmail,
            sampleManager: this.sampleManager,
            requestedById: this.requestedById,
            status: statusValue
        };

        // Set parent context
        if (this.isOverride && this.hasParentContext) {
            requestData.accountId = this.accountId;
            if (this.isOpportunityContext) {
                requestData.opportunityId = this.recordId;
            }
        } else if (this.isStandaloneOverride) {
            if (this.selectedAccountId) {
                requestData.accountId = this.selectedAccountId;
            }
            if (this.selectedOpportunityId) {
                requestData.opportunityId = this.selectedOpportunityId;
            }
        } else if (this.isOpportunityContext) {
            requestData.opportunityId = this.recordId;
            requestData.accountId = this.accountId;
        } else if (this.isAccountContext) {
            requestData.accountId = this.recordId;
        }

        submitSampleRequest({ requestData: requestData })
            .then(result => {
                const msg = statusValue === 'Requested'
                    ? 'Sample request submitted successfully'
                    : 'Sample request saved as draft';
                this._showToast('Success', msg, TOAST_SUCCESS);
                if (this.isOverride) {
                    this[NavigationMixin.Navigate]({
                        type: 'standard__recordPage',
                        attributes: {
                            recordId: result,
                            objectApiName: 'Sample_Request__c',
                            actionName: 'view'
                        }
                    });
                } else {
                    notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
                    this.dispatchEvent(new CloseActionScreenEvent());
                }
            })
            .catch(error => {
                const errorMsg = error.body?.message ?? 'Failed to submit sample request';
                this._showToast('Error', errorMsg, TOAST_ERROR);
            })
            .finally(() => {
                this.isLoading = false;
            });
    }

    _navigateBack() {
        if (this.hasParentContext) {
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: {
                    recordId: this.recordId,
                    objectApiName: this.objectApiName,
                    actionName: 'view'
                }
            });
        } else {
            this[NavigationMixin.Navigate]({
                type: 'standard__objectPage',
                attributes: {
                    objectApiName: 'Sample_Request__c',
                    actionName: 'list'
                },
                state: { filterName: 'All' }
            });
        }
    }

    _hideUtilityBar() {
        if (!this.isOverride) {
            return;
        }
        try {
            const utilityBar = document.querySelector('div.utilitybar');
            if (utilityBar) {
                utilityBar.style.display = 'none';
            }
        } catch (e) {
            // Utility bar not accessible from LWC shadow DOM - expected
        }
    }

    _showUtilityBar() {
        if (!this.isOverride) {
            return;
        }
        try {
            const utilityBar = document.querySelector('div.utilitybar');
            if (utilityBar) {
                utilityBar.style.display = '';
            }
        } catch (e) {
            // Utility bar not accessible from LWC shadow DOM - expected
        }
    }

    _showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}