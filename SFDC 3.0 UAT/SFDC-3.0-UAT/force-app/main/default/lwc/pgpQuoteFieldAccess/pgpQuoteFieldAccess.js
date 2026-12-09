/**
 * ==========================================================================
 *  CONFIGURE QUOTE - FIELD ACCESS          (edit the two lists below)
 * ==========================================================================
 *
 * EDITABLE_FIELDS   fields users may change on the Configure Quote screens.
 * READ_ONLY_FIELDS  fields that must always be greyed out (wins over EDITABLE_FIELDS).
 *
 * Use the field API name, grouped by object. A field in neither list is greyed out.
 * Any field listed as editable gets an input automatically (picklist, number, date or
 * text, from its definition in c/pgpQuoteConfigSchema).
 *
 * These rules still apply on top of the lists:
 *  - field-level security: a field the user cannot update stays greyed out;
 *  - quote status: everything is greyed out unless the quote is Draft or Costing Pricing Rejected;
 *  - Product2 fields (product master data), relationship paths and formulas are always read-only;
 *  - a listed field that is not created in the org yet can be typed into, but is not saved.
 */

export const EDITABLE_FIELDS = {
    Quote: [
        'Inco_Location__c',
        'Packaging__c'
    ],
    QuoteLineItem: [
        // Product information
        'Customer_Part_Description__c',
        'Sort__c',
        // Pricing
        'Base_Price_PGL_Quoted__c',
        'Quantity',
        // Commercial terms
        'Payment_Term_Commercial_Order__c',
        // Packing & logistics
        'Packing_Charges_Quoted__c',
        'Pallet_Type__c',
        'Pallet_Charge__c',
        'Pallet_UOM__c',
        'Qty_Per_Pallet__c',
        'Pallets_Per_Container__c',
        'Warehousing_Chgs_Quoted__c',
        // Development & tooling
        'Development_Charges_Config__c',
        'Deco_Tooling__c',
        'Glass_Tooling__c',
        'Dev_Tool_Payment_Term__c',
        // General terms & lead times
        'Tax_Percentage__c',
        'Additional_Remarks_Charges__c',
        'Lead_Time_Sampling__c',
        'Lead_Time_2nd_Trial__c',
        'Lead_Time_Commercial_Tooling__c',
        'Lead_Time_First_Production__c',
        'Std_Lead_Time__c',
        'Lead_Time_Starts_From__c'
    ],
    // Quote Line Pricing (child object): decoration set (Is_MOQ__c = false) and MOQ columns (Is_MOQ__c = true)
    Quote_Line_Pricing__c: [
        'Quote_Line_Item__c',
        'Is_MOQ__c',
        'MOQ_Number__c',
        'MOQ_Quantity__c',
        'MOQ_For_Glass__c',
        'Increase_Percent__c',
        'Is_Selected__c',
        'Decoration_Type__c',
        'Plain_Glass_Price__c',
        'Printing_Price__c',
        'Coating_Price__c',
        'Hot_Foil_Price__c',
        'Metallization_Price__c',
        'Frosting_Price__c',
        'Other_Decoration_1__c',
        'Other_Decoration_1_Price__c',
        'Other_Decoration_2__c',
        'Other_Decoration_2_Price__c',
        'Packing_Palletisation_Price__c'
    ]
};

export const READ_ONLY_FIELDS = {
    Quote: [
        'QuoteNumber',
        'Status',
        'CurrencyIsoCode',
        'ExpirationDate',
        'LineItemCount',
        'Grand_Total__c',
        // set by the screen on Save (Product-Based / MOQ-Based), not typed by the user
        'Pricing_Method__c',
        // Controlled by Shipping_From__c and sent to SAP - change on the Quote record
        'Inco_Term__c',
        'Payment_Terms__c'
    ],
    QuoteLineItem: [
        // SAP referential values - written only by the SAP price sync
        'Standard_Price_1000_Pcs__c',
        'Base_Price_PGL__c',
        'Warehousing_Chgs__c',
        'Packing_Charges__c',
        'Inland_India_Charges__c',
        'Add_Freight_Charge__c',
        'Freight_Cost_Recvery__c',
        'Freight_Oth_Charg__c',
        'US_Freight_Per1000__c',
        'Pallet_Charges__c',
        'Decoration_charges__c',
        'CFR_DDP_DAT_Price__c'
    ],
    Quote_Line_Pricing__c: [
        // formula
        'Total_Price__c'
    ]
};

// ---------------------------------------------------------------- lookup

const toSets = (config) =>
    Object.fromEntries(Object.entries(config).map(([object, fields]) => [object, new Set(fields.map((f) => f.toLowerCase()))]));

const EDITABLE = toSets(EDITABLE_FIELDS);
const READ_ONLY = toSets(READ_ONLY_FIELDS);

/** True when the lists allow editing `field` on `objectApiName` (org rules are checked separately). */
export function isConfiguredEditable(objectApiName, field) {
    if (!field || field.includes('.')) {
        return false;
    }
    const key = field.toLowerCase();
    const readOnly = READ_ONLY[objectApiName];
    const editable = EDITABLE[objectApiName];
    return !(readOnly && readOnly.has(key)) && !!(editable && editable.has(key));
}