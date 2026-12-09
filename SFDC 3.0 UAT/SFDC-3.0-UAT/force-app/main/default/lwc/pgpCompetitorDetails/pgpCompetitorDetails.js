import { LightningElement,track,wire, api } from 'lwc';
import getCompetitorList from '@salesforce/apex/PGP_CompetitorDetailsController.getCompetitorList';
import getCountryPicklistValues from '@salesforce/apex/PGP_CompetitorDetailsController.getCountryPicklistValues';
import getIncoTermsOptions from '@salesforce/apex/PGP_CompetitorDetailsController.getIncoTermsOptions';
import createOpportunityCompetitor from '@salesforce/apex/PGP_CompetitorDetailsController.createOpportunityCompetitor';
import existingOpportunityCompetitor from '@salesforce/apex/PGP_CompetitorDetailsController.getOpportunityRelatedOppCompetitor';
import getOpportunityLineItems from '@salesforce/apex/PGP_CompetitorDetailsController.getOpportunityLineItems';

import {ShowToastEvent} from 'lightning/platformShowToastEvent';
import {NavigationMixin} from 'lightning/navigation';
import { getRecord } from 'lightning/uiRecordApi';

const RECORDS_PER_PAGE = 6;

// Detail-screen fields, in display order. `type` is the template flag that picks the input.
const DETAIL_FIELDS = [
    { key: 'Name', label: 'Competitor Name', help: 'Selected competitor (read-only). + adds another product row for it, − removes the row', type: 'isName' },
    { key: 'OliId', label: 'Our Product (Line Item)', help: 'Select an Opportunity Line Item to auto-fill PGP Item No and Material No', type: 'isOli' },
    { key: 'PGPItemNo', label: 'PGP Item No.', help: 'Auto-filled from Product when a Line Item is selected', type: 'isText' },
    { key: 'Product', label: 'Competitor Product', help: "Competitor's product name for this deal", type: 'isText' },
    { key: 'Packaging', label: 'Packaging', help: 'Packaging type — type to filter suggestions or enter a custom value', type: 'isSuggest' },
    { key: 'MaterialNo', label: 'Material No.', help: 'Auto-filled from Product when a Line Item is selected', type: 'isText' },
    { key: 'GlassWeight', label: 'Glass Weight', help: 'Glass weight in tonnes', type: 'isText' },
    { key: 'TypeOfGlass', label: 'Type of Glass', help: 'Type of glass offered by the competitor', type: 'isText' },
    { key: 'Decoration', label: 'Decoration', help: 'Does the competitor offer glass decoration for this deal?', type: 'isDecoration' },
    { key: 'EndCustomer', label: 'End Customer', help: "End customer for the competitor's product", type: 'isText' },
    { key: 'GlassPlant', label: 'Glass Plant', help: "Competitor's glass manufacturing plant", type: 'isText' },
    { key: 'PortOfArrival', label: 'Port of Arrival', help: 'Port of arrival — type to filter suggestions or enter a custom value', type: 'isSuggest' },
    { key: 'IncoTerms', label: 'Inco Terms', help: "Incoterm for the competitor's transaction", type: 'isIncoTerms' },
    { key: 'AnnualVolume', label: 'Annual Volume', help: 'Estimated annual material volume', type: 'isNumber', step: '0.01' },
    { key: 'ValueOfBusiness', label: 'Value of Business', help: 'Estimated business value with this competitor', type: 'isText' },
    { key: 'SpecialityInfo', label: 'Speciality Info', help: 'Special product or process information', type: 'isText' },
    { key: 'NoOfFurnance', label: 'No. of Furnance', help: "Number of furnaces at competitor's plant", type: 'isNumber' },
    { key: 'OverallTons', label: 'Overall Tons', help: 'Overall production capacity in tons', type: 'isNumber' },
    { key: 'CompetitorCountry', label: 'Competitor Country', help: "Pick from the competitor's countries. + shows all countries; a new pick is added to the competitor record on submit", type: 'isCompCountry' },
    { key: 'OriginCountry', label: 'Country Of Bottle Origin', help: 'Country of origin — type to filter suggestions or enter a custom value', type: 'isSuggest' },
    { key: 'Price', label: 'Competitor Bottle Price', help: "Competitor's price (numbers only)", type: 'isPrice' },
    { key: 'TargetPrice', label: 'Target Price', help: 'Our target price against this competitor product', type: 'isCurrency' },
    { key: 'SourceOfInformation', label: 'Source of Information', help: 'Where this competitor information came from', type: 'isText' },
    { key: 'AdditionalComments', label: 'Additional Comments', help: 'Any additional notes or remarks', type: 'isText' },
    { key: 'LostTo', label: 'Lost to', help: 'Check if the opportunity was lost to this competitor', type: 'isCheckbox' }
];

export default class PgpCompetitorDetails extends NavigationMixin(LightningElement) {
@track filteredData =[];
@track selectedRows=[];
@track selectedCurrency=[];
@track paginatedData = [];
@track currentPage = 1;
@track totalPages = 0;
@track disablePrevious = true;
@track disableNext = true;
@api recordId;
@api mode; // 'edit' = Edit Competitor button: skip Step 1, open existing rows
selectedCompetitors=0;
competitorMap = new Map();
competitorDetailMap = new Map();
displayParent = true;
displayChild = false;
showfilter = false;
showTable = false;
countries = [];
incoTermsOptions = [];
errorMessage;
allData=[];
isLoading=true;
isSaving=false;
selectedCompIds = new Set();
existingOppCompData=[];
@track filters={
    Country:'',
    Name:''
}

@track oliData = [];

@track activeSuggestionIndex = null;
@track activeSuggestionField = null;
suggestionFilter = '';

get oliOptions() {
    let opts = [{ label: '-- None (Opportunity Level) --', value: '' }];
    if (this.oliData && this.oliData.length > 0) {
        this.oliData.forEach(oli => {
            opts.push({ label: oli.productName, value: oli.oliId });
        });
    }
    return opts;
}

loadOliData() {
    getOpportunityLineItems({ oppId: this.recordId })
        .then(result => { this.oliData = result || []; })
        .catch(error => {
            console.log('Error loading OLIs', error);
            this.oliData = [];
        });
}



@track columns =[
    {label:'Competitor Name', fieldName:'Name', type:'text', hideDefaultActions:true},
    {label:'Competitor Country', fieldName:'CountryDisplay', type:'text', wrapText:true, hideDefaultActions:true},
    {label:'Type of Glass', fieldName:'Type_of_Glass__c', type:'text', hideDefaultActions:true},
    {label:'Packaging', fieldName:'Packaging__c', type:'text', hideDefaultActions:true},
    {label:'Decoration', fieldName:'Decoration__c', type:'text', hideDefaultActions:true},
    {label:'Glass Weight (Tonne)', fieldName:'Glass_Weight_in_Tonne__c', type:'number', typeAttributes:{maximumFractionDigits:2}, hideDefaultActions:true},
    {label:'Overall Tons', fieldName:'Overall_Tons__c', type:'number', hideDefaultActions:true},
    {label:'No. of Furnance', fieldName:'No_of_Furnance__c', type:'number', hideDefaultActions:true}
];

@track opportunityCompetitorColumns ={
    Name : 'Competitor Name',
    Origin : 'Country Of Bottle Origin',
    Product : 'Competitor Product',
    Comments : 'Additional Comments',
    Price : 'Competitor Bottle Price',
    LostTo : 'Lost to'
};

@wire(getCountryPicklistValues)
wiredCountries({ error, data }) {
    if (data) {
        this.countries = data.map(country => {
            return { label: country, value: country };
        });
    } else if (error) {
        this.error = error;
    }
}

@wire(getIncoTermsOptions)
wiredIncoTerms({ data }) {
    if (data) {
        this.incoTermsOptions = [{ label: '-- None --', value: '' }, ...data];
    }
}

@wire(getCompetitorList)
wiredData({data, error}) {
    if (data) {
        if(data.length > 0){
            this.allData = data.map(c => {
                const countryList = (c.Competitor_Countries__c || '').split(';').filter(Boolean);
                if (!countryList.length && c.Competitor_Country__c) countryList.push(c.Competitor_Country__c);
                return { ...c, countryList, CountryDisplay: countryList.join(', ') };
            });
            let compMap = new Map();
            let detailMap = new Map();
            for(let i=0; i < this.allData.length; i++){
                compMap.set(this.allData[i].Id, this.allData[i].Name);
                detailMap.set(this.allData[i].Id, {
                    Product: this.allData[i].Product__c || '',
                    PGPItemNo: this.allData[i].PGP_Item_No__c || '',
                    Packaging: this.allData[i].Packaging__c || '',
                    MaterialNo: this.allData[i].Material_No__c || '',
                    GlassWeight: this.allData[i].Glass_Weight_in_Tonne__c != null ? String(this.allData[i].Glass_Weight_in_Tonne__c) : '',
                    TypeOfGlass: this.allData[i].Type_of_Glass__c || '',
                    Decoration: this.allData[i].Decoration__c || '',
                    Price: this.allData[i].Price__c || 0,
                    PortOfArrival: this.allData[i].Port_of_Arrival__c || '',
                    ValueOfBusiness: this.allData[i].Value_of_Business__c || '',
                    GlassPlant: '',
                    SpecialityInfo: this.allData[i].Speciality_Information__c || '',
                    NoOfFurnance: this.allData[i].No_of_Furnance__c,
                    OverallTons: this.allData[i].Overall_Tons__c,
                    IncoTerms: this.allData[i].Inco_Terms__c || '',
                    SourceOfInformation: this.allData[i].Source_of_Information__c || '',
                    AnnualVolume: this.allData[i].Annual_Volume__c,
                    EndCustomer: this.allData[i].End_Customer__c || '',
                    Countries: (this.allData[i].Competitor_Countries__c || '').split(';').filter(Boolean)
                });
            }
            this.competitorMap = compMap;
            this.competitorDetailMap = detailMap;
            this.filterData();
        }
        this.isLoading=false;
    }else if(error){
        this.isLoading=false;
        console.log('Error',error.body.message);
        this.showToast('Error', 'Could not load competitors. Refresh the page and try again.', 'error');
    }
}

get hasResults() {
    return !this.isLoading && this.filteredData.length > 0;
}

get hasNoResults() {
    return !this.isLoading && this.filteredData.length === 0;
}

connectedCallback(){
    console.log('this.recordId', this.recordId);
    this.getExistingOppCompetitors(this.recordId);
    if (this.isOpportunity) {
        this.loadOliData();
    }
}

closeFilter(){
    this.showfilter=false;
}

getExistingOppCompetitors(recordId) {
    existingOpportunityCompetitor({ oppRecId: recordId })
        .then(result => {
            this.existingOppCompData = result;
            this.selectedCompIds = new Set(this.selectedRows);
            this.updatePaginatedData();
            if (this.mode === 'edit') {
                if (result && result.length) {
                    this.handleNext();
                } else {
                    this.showToast('Info', 'No competitors to edit yet. Select competitors to add.', 'info');
                }
            }
        })
        .catch(error => {
            console.log('Error', error.body.message);
        });
}

handlefilterChange(event){
    const field = event.target.dataset.id;
    this.filters[field]= event.target.value;
    this.filterData();
}

handleCheckboxChange(event){
    const name =event.target.name;
    if(name === 'Country'){
        this.selectedCurrency = event.target.value;
    }
    this.filterData();
}


handleRowSelection(event) {
    const selectedRows = event.detail.selectedRows.map(row => row.Id);
    selectedRows.forEach(id => {
        if (!this.selectedRows.includes(id)) {
            this.selectedRows.push(id);
        }
    });
    this.selectedRows = this.selectedRows.filter(id => selectedRows.includes(id));
}


filterData(){
    this.filteredData = this.allData.filter(item =>{
        const productName = this.filters.Name ? item.Name.toLowerCase().includes(this.filters.Name.toLowerCase()) : true;
        const currency = this.selectedCurrency.length ? this.selectedCurrency.some(c => item.countryList.includes(c)) : true;

        return productName && currency;
    });

    this.totalPages = Math.ceil(this.filteredData.length / RECORDS_PER_PAGE);
    if (this.currentPage > this.totalPages && this.totalPages > 0) {
    this.currentPage = this.totalPages;
}

        this.updatePaginatedData();
}

updatePaginatedData() {
    const startIndex = (this.currentPage - 1) * RECORDS_PER_PAGE;
    const endIndex = startIndex + RECORDS_PER_PAGE;
    this.paginatedData = this.filteredData.slice(startIndex, endIndex);
    const datatable = this.template.querySelector('lightning-datatable');
    if (datatable) {
        datatable.selectedRows = this.selectedRows.filter(row => {
            return this.paginatedData.some(data => data.Id === row);
        });
    }
    this.disablePrevious = this.currentPage === 1;
    this.disableNext = this.currentPage === this.totalPages;
}

handlePreviousPage() {
    if (this.currentPage > 1) {
        this.currentPage--;
        this.updatePaginatedData();
    }
}

handleNextPage() {
        this.currentPage++;
        this.updatePaginatedData();
}

handleFilter(){
    this.showfilter = !this.showfilter;
}

selectedCompetitorRows = [];
getRowSelection(event){
        let updatedItemsSet = new Set();
    let selectedItemsSet = new Set(this.selectedRows);
    let loadedItemsSet = new Set();

    this.paginatedData.map((ele) => {
        loadedItemsSet.add(ele.Id);
    });

    if (event.detail.selectedRows) {
        event.detail.selectedRows.map((ele) => {
            updatedItemsSet.add(ele.Id);
        });
        updatedItemsSet.forEach((id) => {
            if (!selectedItemsSet.has(id)) {
                selectedItemsSet.add(id);
            }
        });
    }

    loadedItemsSet.forEach((id) => {
        if (selectedItemsSet.has(id) && !updatedItemsSet.has(id)) {
            selectedItemsSet.delete(id);
        }
    });

    this.selectedRows = [...selectedItemsSet];
    this.selectedCompetitors = this.selectedRows.length;
}

oppCompetitorData;
oppCompetitorDataCopy;
_rowKey = 0;
handleNext(){

    // Existing rows (e.g. carried over from Lead conversion) can be edited without picking a new competitor
    if(this.selectedRows.length < 1 && !(this.existingOppCompData && this.existingOppCompData.length)){
        this.showToast('Error', 'Please select atleast one competitor', 'error');
    }
    else{
        this.oppCompetitorData = this.selectedRows.map(comp => {
            const details = this.competitorDetailMap.get(comp) || {};
            return {
                rowKey: ++this._rowKey,
                OpportunityId : this.recordId,
                CompetitorId: comp,
                Name: this.competitorMap.get(comp),
                Price: details.Price || 0,
                OriginCountry: '',
                CompetitorCountry: '',
                LostTo: false,
                Product: details.Product || '',
                AdditionalComments: '',
                OliId: '',
                PGPItemNo: details.PGPItemNo || '',
                Packaging: details.Packaging || '',
                MaterialNo: details.MaterialNo || '',
                GlassWeight: details.GlassWeight || '',
                TypeOfGlass: details.TypeOfGlass || '',
                Decoration: details.Decoration || '',
                PortOfArrival: details.PortOfArrival || '',
                ValueOfBusiness: details.ValueOfBusiness || '',
                GlassPlant: details.GlassPlant || '',
                SpecialityInfo: details.SpecialityInfo || '',
                NoOfFurnance: details.NoOfFurnance,
                OverallTons: details.OverallTons,
                IncoTerms: details.IncoTerms || '',
                SourceOfInformation: details.SourceOfInformation || '',
                AnnualVolume: details.AnnualVolume,
                EndCustomer: details.EndCustomer || '',
                TargetPrice: null
            }
        })

        // assign rowKeys to existing records too
        const existingWithKeys = this.existingOppCompData.map(item => {
            return { ...item, rowKey: ++this._rowKey };
        });
        this.oppCompetitorDataCopy = [...existingWithKeys, ...this.oppCompetitorData];
        this.displayParent = false;
        this.displayChild = true;
    }
}

handleAddLine(event) {
    const index = parseInt(event.target.dataset.id, 10);
    const sourceRow = this.oppCompetitorDataCopy[index];
    const newRow = {
        rowKey: ++this._rowKey,
        OpportunityId: sourceRow.OpportunityId,
        CompetitorId: sourceRow.CompetitorId,
        Name: sourceRow.Name,
        Price: sourceRow.Price,
        OriginCountry: sourceRow.OriginCountry,
        CompetitorCountry: sourceRow.CompetitorCountry,
        CountryShowAll: sourceRow.CountryShowAll,
        PickCompetitor: !this.isOpportunity,
        LostTo: false,
        Product: sourceRow.Product,
        AdditionalComments: '',
        OliId: '',
        PGPItemNo: sourceRow.PGPItemNo,
        Packaging: sourceRow.Packaging,
        MaterialNo: sourceRow.MaterialNo,
        GlassWeight: sourceRow.GlassWeight,
        TypeOfGlass: sourceRow.TypeOfGlass,
        Decoration: sourceRow.Decoration,
        PortOfArrival: sourceRow.PortOfArrival,
        ValueOfBusiness: sourceRow.ValueOfBusiness,
        GlassPlant: sourceRow.GlassPlant,
        SpecialityInfo: sourceRow.SpecialityInfo,
        NoOfFurnance: sourceRow.NoOfFurnance,
        OverallTons: sourceRow.OverallTons,
        IncoTerms: sourceRow.IncoTerms,
        SourceOfInformation: sourceRow.SourceOfInformation,
        AnnualVolume: sourceRow.AnnualVolume,
        EndCustomer: sourceRow.EndCustomer,
        TargetPrice: sourceRow.TargetPrice
    };
    const updated = [...this.oppCompetitorDataCopy];
    updated.splice(index + 1, 0, newRow);
    this.oppCompetitorDataCopy = updated;
}

handleRemoveLine(event) {
    const index = parseInt(event.target.dataset.id, 10);
    if (this.oppCompetitorDataCopy.length <= 1) {
        this.showToast('Warning', 'At least one competitor row is required', 'warning');
        return;
    }
    const updated = [...this.oppCompetitorDataCopy];
    updated.splice(index, 1);
    this.oppCompetitorDataCopy = updated;
}

disabled = false
async handleSave(){
    if(this.errorMessage || this.isSaving){
        return;
    }
    this.isSaving = true; // stays true after success so the user can't resubmit before the redirect
    try {
        await createOpportunityCompetitor({opportunityCompetitors : JSON.stringify(this.oppCompetitorDataCopy)});
        this.showToast('Success', 'Competitors added successfully!', 'success');
        this.disabled = true;
        this.timeoutId = setTimeout(() => {
        window.open(`/lightning/r/${this.recordId}/view`,'_self');
        }, 3000);
    } catch (error) {
        this.isSaving = false;
        const body = (error && error.body) || {};
        const fieldErrors = Object.values(body.fieldErrors || {}).flat();
        const errorMessage = (body.pageErrors && body.pageErrors.length && body.pageErrors[0].message)
            || (fieldErrors.length && fieldErrors[0].message)
            || body.message;
        this.showToast('Error', errorMessage || 'Error Occured while adding Competitors!', 'error');
    }
}

showToast(title, message, variant) {
    const event = new ShowToastEvent({
        title: title,
        message: message,
        variant: variant
    });
    this.dispatchEvent(event);
}

get selectedLabel() {
    return `Selected (${this.selectedRows.length})`;
}

// ---- Step 1 header / chips ----
get contextObject() {
    const id = String(this.recordId || '');
    if (id.startsWith('006')) return 'Opportunity';
    if (id.startsWith('00Q')) return 'Lead';
    if (id.startsWith('001')) return 'Account';
    return '';
}

get contextIcon() {
    return { Opportunity: 'standard:opportunity', Lead: 'standard:lead', Account: 'standard:account' }[this.contextObject]
        || 'standard:opportunity';
}

get nameFields() {
    return this.contextObject ? [`${this.contextObject}.Name`] : [];
}

recordName;
@wire(getRecord, { recordId: '$recordId', optionalFields: '$nameFields' })
wiredContextRecord({ data }) {
    this.recordName = data && data.fields.Name ? data.fields.Name.value : '';
}

get contextLabel() {
    return this.recordName ? `${this.contextObject}: ${this.recordName}` : this.contextObject;
}

get selectionHint() {
    return `Pick the competitors for this ${(this.contextObject || 'record').toLowerCase()}, then click Next.`;
}

get hasSelection() {
    return this.selectedRows.length > 0;
}

get selectedPills() {
    return this.selectedRows.map(id => ({ name: id, label: this.competitorMap.get(id) || id }));
}

handleSelectedPillRemove(event) {
    const id = event.detail.item.name;
    this.selectedRows = this.selectedRows.filter(r => r !== id);
    this.selectedCompetitors = this.selectedRows.length;
}

get hasCountryFilter() {
    return this.selectedCurrency && this.selectedCurrency.length > 0;
}

get countryPills() {
    return (this.selectedCurrency || []).map(c => ({ name: c, label: c }));
}

handleCountryPillRemove(event) {
    this.selectedCurrency = this.selectedCurrency.filter(c => c !== event.detail.item.name);
    this.filterData();
}

handleClearFilters() {
    this.selectedCurrency = [];
    this.filterData();
}

get showingLabel() {
    const total = this.filteredData.length;
    const start = (this.currentPage - 1) * RECORDS_PER_PAGE + 1;
    const end = Math.min(start + RECORDS_PER_PAGE - 1, total);
    return `Showing ${start}–${end} of ${total}`;
}

_distinctValues(field) {
    if (!this.allData) return [];
    const vals = new Set();
    this.allData.forEach(c => { if (c[field]) vals.add(c[field]); });
    return [...vals].sort();
}

get filteredSuggestions() {
    if (this.activeSuggestionField == null) return [];
    const filter = this.suggestionFilter.toLowerCase();
    if (this.activeSuggestionField === 'OriginCountry') {
        return this.countries.filter(c => !filter || c.label.toLowerCase().includes(filter));
    }
    const fieldMap = { Packaging: 'Packaging__c', PortOfArrival: 'Port_of_Arrival__c' };
    const apiField = fieldMap[this.activeSuggestionField];
    if (!apiField) return [];
    return this._distinctValues(apiField)
        .filter(v => !filter || v.toLowerCase().includes(filter))
        .map(v => ({ label: v, value: v }));
}

// ---- Detail view: Horizontal (one row per entry) / Vertical (one row per field) ----
// Opened from Opportunity, Lead or Account. Line Item, PGP Item No. and Lost to only apply to Opportunity.
get isOpportunity() {
    return String(this.recordId || '').startsWith('006');
}

get detailFields() {
    const oppOnly = ['OliId', 'PGPItemNo', 'LostTo'];
    if (this.isOpportunity) return DETAIL_FIELDS;
    return DETAIL_FIELDS.filter(f => !oppOnly.includes(f.key)).map(f => (f.key === 'Name'
        ? { ...f, help: 'Selected competitor. + adds a row where you can pick another competitor, − removes the row' }
        : f));
}
viewMode = 'horizontal';

get horizontalLabelClass() {
    return this.isVertical ? 'toggle-label' : 'toggle-label toggle-label_active';
}

get verticalLabelClass() {
    return this.isVertical ? 'toggle-label toggle-label_active' : 'toggle-label';
}

get isVertical() {
    return this.viewMode === 'vertical';
}

get stepSubtitle() {
    return this.displayChild
        ? 'Step 2 of 2 · Enter competitor details'
        : 'Step 1 of 2 · Select competitors';
}

get isHorizontal() {
    return !this.isVertical;
}

get tableClass() {
    return `slds-table slds-table_cell-buffer slds-table_bordered slds-no-row-hover competitor-detail-table ${this.viewMode}`;
}

handleViewToggle(event) {
    this.viewMode = event.target.checked ? 'vertical' : 'horizontal';
}

// Same cells in both views, only transposed. Every input keeps data-id = entry index and
// data-field = wrapper key, so the existing change/add/remove handlers work unchanged.
get gridRows() {
    const rows = this.oppCompetitorDataCopy || [];
    const hasSugg = this.filteredSuggestions.length > 0;
    const cell = (row, idx, f) => ({
        key: `${row.rowKey}-${f.key}`,
        index: idx,
        field: f.key,
        label: f.label,
        value: row[f.key],
        [f.type]: true,
        step: f.step || '1',
        options: f.type === 'isCompCountry' ? this.countryOptionsFor(row) : null,
        pickCompetitor: f.type === 'isName' && !!row.PickCompetitor,
        competitorId: row.CompetitorId,
        showSuggestions: f.type === 'isSuggest' && hasSugg
            && this.activeSuggestionIndex === idx && this.activeSuggestionField === f.key
    });
    if (this.isVertical) {
        return this.detailFields.map(f => ({
            key: f.key,
            label: f.label,
            help: f.help,
            cells: rows.map((row, idx) => cell(row, idx, f))
        }));
    }
    return rows.map((row, idx) => ({
        key: row.rowKey,
        cells: this.detailFields.map(f => cell(row, idx, f))
    }));
}

// Competitor Country dropdown: the competitor master's countries; "+" (or a master with none) shows the full list.
countryOptionsFor(row) {
    const master = (this.competitorDetailMap.get(row.CompetitorId) || {}).Countries || [];
    if (row.CountryShowAll || !master.length) return this.countries;
    const labels = row.CompetitorCountry && !master.includes(row.CompetitorCountry)
        ? [...master, row.CompetitorCountry] : master;
    return labels.map(l => ({ label: l, value: l }));
}

// Lead/Account "+" row: pick any competitor; refill the row from that competitor's master data.
get competitorOptions() {
    return (this.allData || []).map(c => ({ label: c.Name, value: c.Id }));
}

handleCompetitorPick(event) {
    const index = parseInt(event.target.dataset.id, 10);
    const compId = event.detail.value;
    const d = this.competitorDetailMap.get(compId) || {};
    const updated = [...this.oppCompetitorDataCopy];
    updated[index] = {
        ...updated[index],
        CompetitorId: compId,
        Name: this.competitorMap.get(compId),
        CompetitorCountry: '',
        CountryShowAll: false,
        Price: d.Price || 0,
        Product: d.Product || '',
        Packaging: d.Packaging || '',
        MaterialNo: d.MaterialNo || '',
        GlassWeight: d.GlassWeight || '',
        TypeOfGlass: d.TypeOfGlass || '',
        Decoration: d.Decoration || '',
        PortOfArrival: d.PortOfArrival || '',
        ValueOfBusiness: d.ValueOfBusiness || '',
        GlassPlant: d.GlassPlant || '',
        SpecialityInfo: d.SpecialityInfo || '',
        NoOfFurnance: d.NoOfFurnance,
        OverallTons: d.OverallTons,
        IncoTerms: d.IncoTerms || '',
        SourceOfInformation: d.SourceOfInformation || '',
        AnnualVolume: d.AnnualVolume,
        EndCustomer: d.EndCustomer || ''
    };
    this.oppCompetitorDataCopy = updated;
}

handleShowAllCountries(event) {
    const index = parseInt(event.currentTarget.dataset.id, 10);
    const updated = [...this.oppCompetitorDataCopy];
    updated[index] = { ...updated[index], CountryShowAll: true };
    this.oppCompetitorDataCopy = updated;
}

handleComboChange(event) {
    const index = parseInt(event.target.dataset.id, 10);
    const updated = [...this.oppCompetitorDataCopy];
    updated[index] = { ...updated[index], [event.target.dataset.field]: event.detail.value };
    this.oppCompetitorDataCopy = updated;
}

handleCreateCompetitor() {
    this[NavigationMixin.Navigate]({
        type: 'standard__objectPage',
        attributes: {
            objectApiName: 'Competitor__c',
            actionName: 'new'
        }
    });
}

navigateBackToOpportunity(){
    window.open(`/lightning/r/${this.recordId}/view`,'_self');
}

handleBack(){
    var selectedRec = this.oppCompetitorData.map(item => item.CompetitorId);
    this.selectedRows = selectedRec;
    this.displayParent = true;
    this.displayChild = false;
}

handleInputChange(event) {
    const field = event.target.dataset.field;
    const index = parseInt(event.target.dataset.id, 10);
    let val = event.target.type === 'checkbox' ? event.target.checked : event.target.value;
    if (event.target.type === 'number' && val === '') {
        val = null; // Apex can't read "" into a Decimal
    }
    const updated = [...this.oppCompetitorDataCopy];
    updated[index] = { ...updated[index], [field]: val };
    this.oppCompetitorDataCopy = updated;
}

handleSuggestionFocus(event) {
    this.activeSuggestionIndex = parseInt(event.target.dataset.id, 10);
    this.activeSuggestionField = event.target.dataset.field;
    this.suggestionFilter = event.target.value || '';
}

handleSuggestionInput(event) {
    const field = event.target.dataset.field;
    const index = parseInt(event.target.dataset.id, 10);
    this.suggestionFilter = event.target.value || '';
    const updated = [...this.oppCompetitorDataCopy];
    updated[index] = { ...updated[index], [field]: event.target.value };
    this.oppCompetitorDataCopy = updated;
}

handleSuggestionBlur() {
    // eslint-disable-next-line @lwc/lwc/no-async-operation
    setTimeout(() => {
        this.activeSuggestionIndex = null;
        this.activeSuggestionField = null;
    }, 200);
}

handleSuggestionSelect(event) {
    const value = event.currentTarget.dataset.value;
    const index = this.activeSuggestionIndex;
    const field = this.activeSuggestionField;
    if (index != null && field) {
        const updated = [...this.oppCompetitorDataCopy];
        updated[index] = { ...updated[index], [field]: value };
        this.oppCompetitorDataCopy = updated;
    }
    this.activeSuggestionIndex = null;
    this.activeSuggestionField = null;
}

handleOliChange(event) {
    const index = parseInt(event.target.dataset.id, 10);
    const oliId = event.detail.value;
    const updated = [...this.oppCompetitorDataCopy];
    updated[index] = { ...updated[index], OliId: oliId };

    if (oliId) {
        const oli = this.oliData.find(o => o.oliId === oliId);
        if (oli) {
            if (oli.pgpItemNo) updated[index].PGPItemNo = oli.pgpItemNo;
            if (oli.materialNo) updated[index].MaterialNo = oli.materialNo;
        }
    }

    this.oppCompetitorDataCopy = updated;
}

handleDecorationChange(event) {
    const index = parseInt(event.target.dataset.id, 10);
    const updated = [...this.oppCompetitorDataCopy];
    updated[index] = { ...updated[index], Decoration: event.detail.value };
    this.oppCompetitorDataCopy = updated;
}

get decorationOptions() {
    return [
        { label: '-- None --', value: '' },
        { label: 'Yes', value: 'Yes' },
        { label: 'No', value: 'No' }
    ];
}

@track errorMessage = '';
handlePriceChange(event) {
    const index = parseInt(event.target.dataset.id, 10);
    const value = event.target.value.trim();
    const updated = [...this.oppCompetitorDataCopy];

    if (isNaN(value)) {
        this.errorMessage = 'Please enter a valid number for the price.';
        updated[index] = { ...updated[index], Price: value };
    } else if (!value) {
        updated[index] = { ...updated[index], Price: 0 };
    } else {
        this.errorMessage = '';
        updated[index] = { ...updated[index], Price: parseFloat(value) };
    }

    this.oppCompetitorDataCopy = updated;

    let isPriceText = false;
    for (let i = 0; i < this.oppCompetitorDataCopy.length; i++) {
        if (isNaN(this.oppCompetitorDataCopy[i].Price)) {
            isPriceText = true;
            break;
        }
    }

    if (isPriceText) {
        this.errorMessage = 'Please enter a valid number for the price.';
    } else {
        this.errorMessage = '';
    }
}

}