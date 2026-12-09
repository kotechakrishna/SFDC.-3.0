/**
 * GenericUtility
 * Reusable utility class for common operations shared across controllers.
 * Centralizes picklist field extraction, active product search, and
 * other generic helpers to eliminate code duplication.
 */
public with sharing class GenericUtility {

    /*
     * Returns active picklist entries as a list of label-value maps.
     * Each map contains 'label' (display text) and 'value' (API value).
     * Use this when an LWC combobox or dual-listbox needs picklist options.
     *
     * @param field - Schema.SObjectField reference (e.g. Sample_Request__c.Plant__c)
     * @return List<Map<String, String>> - [{label: 'Plant 1110', value: '1110'}, ...]
     */
    public static List<Map<String, String>> getPicklistEntries(Schema.SObjectField field) {
        List<Map<String, String>> entries = new List<Map<String, String>>();
        for (Schema.PicklistEntry entry : field.getDescribe().getPicklistValues()) {
            if (entry.isActive()) {
                Map<String, String> entryMap = new Map<String, String>();
                entryMap.put('label', entry.getLabel());
                entryMap.put('value', entry.getValue());
                entries.add(entryMap);
            }
        }
        return entries;
    }

    /*
     * Returns active picklist entries as a Map of value to label.
     * Use this when you need a quick lookup of picklist code to display name
     * (e.g. mapping plant codes to plant names for display in a table).
     *
     * @param field - Schema.SObjectField reference (e.g. Sample_Request__c.Plant__c)
     * @return Map<String, String> - {'1110': 'Plant 1110', '1120': 'Plant 1120', ...}
     */
    public static Map<String, String> getPicklistValueToLabelMap(Schema.SObjectField field) {
        Map<String, String> valueToLabel = new Map<String, String>();
        for (Schema.PicklistEntry entry : field.getDescribe().getPicklistValues()) {
            if (entry.isActive()) {
                valueToLabel.put(entry.getValue(), entry.getLabel());
            }
        }
        return valueToLabel;
    }

    /*
     * Returns active picklist labels as a simple list of strings.
     * Use this when only the display labels are needed
     * (e.g. populating a filter list or combobox that uses labels as values).
     *
     * @param field - Schema.SObjectField reference (e.g. Competitor__c.Competitor_Country__c)
     * @return List<String> - ['India', 'USA', 'Germany', ...]
     */
    public static List<String> getPicklistLabels(Schema.SObjectField field) {
        List<String> labels = new List<String>();
        for (Schema.PicklistEntry entry : field.getDescribe().getPicklistValues()) {
            if (entry.isActive()) {
                labels.add(entry.getLabel());
            }
        }
        return labels;
    }

    /*
     * Searches active products by name and returns results with material code.
     * Material code is resolved as ProductCode first, falling back to Unique_Product_SKU__c.
     * Products without any material code are excluded from results.
     *
     * @param searchTerm - partial product name to search (LIKE match), null/blank returns all
     * @param maxResults - maximum number of results to return
     * @return List<Map<String, String>> - [{id, name, productCode}, ...]
     */
    public static List<Map<String, String>> searchActiveProducts(String searchTerm, Integer maxResults) {
        String searchKey = '%' + (searchTerm == null ? '' : searchTerm) + '%';
        List<Map<String, String>> productOptions = new List<Map<String, String>>();

        List<Product2> products = [
            SELECT Id, Name, ProductCode, Unique_Product_SKU__c, Packaging_Style__c
            FROM Product2
            WHERE IsActive = true
            AND Name LIKE :searchKey
            ORDER BY Name ASC
            LIMIT :maxResults
        ];

        for (Product2 prod : products) {
            String materialCode = String.isNotBlank(prod.ProductCode)
                ? prod.ProductCode
                : prod.Unique_Product_SKU__c;
            if (String.isBlank(materialCode)) {
                continue;
            }
            String displayName = prod.Name;
            if (String.isNotBlank(prod.Packaging_Style__c)) {
                displayName += ' — ' + prod.Packaging_Style__c;
            }
            Map<String, String> option = new Map<String, String>();
            option.put('id', prod.Id);
            option.put('name', displayName);
            option.put('productCode', materialCode);
            option.put('packagingStyle', prod.Packaging_Style__c != null ? prod.Packaging_Style__c : '');
            productOptions.add(option);
        }

        return productOptions;
    }

    /*
     * Resolves the material code for a given product.
     * Prefers ProductCode; falls back to Unique_Product_SKU__c.
     * Returns empty string if neither field has a value, or product not found.
     *
     * @param productId - Id of the Product2 record
     * @return String - material code (ProductCode or Unique_Product_SKU__c), or ''
     */
    public static String getMaterialCode(Id productId) {
        if (productId == null) {
            return '';
        }
        List<Product2> products = [
            SELECT ProductCode, Unique_Product_SKU__c
            FROM Product2
            WHERE Id = :productId
            LIMIT 1
        ];
        if (products.isEmpty()) {
            return '';
        }
        String code = products[0].ProductCode;
        if (String.isBlank(code)) {
            code = products[0].Unique_Product_SKU__c;
        }
        return String.isNotBlank(code) ? code : '';
    }
}