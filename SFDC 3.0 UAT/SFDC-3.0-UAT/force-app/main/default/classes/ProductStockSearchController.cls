// ProductStockSearchController: Controller for the productStockSearch LWC component.
// Fetches plant-level unrestricted stock from SAP via CPI for one or more products.
// Used on Product2 record page (single product auto-fetch) and as a standalone tab (multi-product selection).
public with sharing class ProductStockSearchController {
    
    // Endpoint developer name in API_Endpoint__mdt for the Product Stock Search CPI endpoint
    private static final String ENDPOINT_DEV_NAME = 'Product_Stock_Search';
    
    // Fetches stock data for a single product from the record page context.
    // Resolves material code via GenericUtility and delegates to getMultiProductStock.
    @AuraEnabled
    public static SAPResponseWrapper getProductStock(Id productId) {
        SAPResponseWrapper result = new SAPResponseWrapper();
        
        if (productId == null) {
            result.responseBody = 'Error: Product ID is required.';
            result.statusCode = 400;
            result.message = 'Error: Product ID is required.';
            return result;
        }
        
        String materialCode = GenericUtility.getMaterialCode(productId);
        
        if (String.isBlank(materialCode)) {
            result.responseBody = 'Error: Product not found or has no ProductCode / Unique Product SKU.';
            result.statusCode = 404;
            result.message = 'Error: Product not found or has no ProductCode / Unique Product SKU.';
            return result;
        }
        
        return getMultiProductStock(new List<String>{ materialCode });
    }
    
    // Sends multiple product/material codes to the CPI ProductStockSearch endpoint.
    // Returns plant-level stock data grouped by material in the response body.
    // If the batch call fails, falls back to per-material calls so one bad SKU
    // or a transient SAP error doesn't kill the whole dashboard.
    @AuraEnabled
    public static SAPResponseWrapper getMultiProductStock(List<String> productCodes) {
        if (productCodes == null || productCodes.isEmpty()) {
            SAPResponseWrapper err = new SAPResponseWrapper();
            err.responseBody = 'Error: At least one product code is required.';
            err.statusCode = 400;
            err.message = 'Error: At least one product code is required.';
            return err;
        }

        SAPResponseWrapper first = callSap(productCodes);
        if (first.statusCode == 200 || productCodes.size() == 1) {
            return first;
        }

        // Batch failed with 2+ materials — split and salvage what we can.
        List<Object> salvaged = new List<Object>();
        List<String> failed = new List<String>();
        for (String code : productCodes) {
            SAPResponseWrapper one = callSap(new List<String>{ code });
            if (one.statusCode == 200 && String.isNotBlank(one.responseBody)) {
                try {
                    Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(one.responseBody);
                    Object mats = body.get('Materials');
                    if (mats instanceof List<Object>) {
                        salvaged.addAll((List<Object>) mats);
                    } else if (mats != null) {
                        salvaged.add(mats);
                    }
                } catch (Exception e) {
                    failed.add(code);
                }
            } else {
                failed.add(code);
            }
        }

        SAPResponseWrapper agg = new SAPResponseWrapper();
        if (salvaged.isEmpty()) {
            agg.statusCode = first.statusCode;
            agg.responseBody = first.responseBody;
            agg.message = 'SAP is temporarily unavailable. Please try again. (' + first.message + ')';
        } else {
            agg.statusCode = 200;
            agg.responseBody = JSON.serialize(new Map<String, Object>{ 'Materials' => salvaged });
            agg.message = failed.isEmpty()
                ? null
                : 'Partial result: SAP could not return data for: ' + String.join(failed, ', ');
        }
        return agg;
    }

    // Single CPI callout for N materials.
    private static SAPResponseWrapper callSap(List<String> codes) {
        List<Map<String, String>> materialsList = new List<Map<String, String>>();
        for (String code : codes) {
            Map<String, String> entry = new Map<String, String>();
            entry.put('Material', code);
            entry.put('Plant_Code', '');
            materialsList.add(entry);
        }
        Map<String, Object> requestMap = new Map<String, Object>();
        requestMap.put('Materials', materialsList);
        return HttpUtil.sendPostRequest(ENDPOINT_DEV_NAME, JSON.serialize(requestMap));
    }
    
    // Returns a map of plant code to plant name from the Manufacturing_Plant global value set.
    // Used by the LWC to display human-readable plant names instead of raw codes.
    @AuraEnabled(cacheable=true)
    public static Map<String, String> getPlantMapping() {
        return GenericUtility.getPicklistValueToLabelMap(Sample_Request__c.Plant__c);
    }
    
    // Searches active products for the dual-listbox in tab mode.
    // Returns list of maps with id, name, and productCode (material code) for each matching product.
    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> getActiveProducts(String searchTerm) {
        return GenericUtility.searchActiveProducts(searchTerm, 50);
    }

    // Searches active products by Name, ProductCode, or Unique_Product_SKU__c for the dashboard material picker.
    @AuraEnabled(cacheable=true)
    public static List<Map<String, String>> searchProductsByCodeOrName(String searchTerm) {
        String key = '%' + (searchTerm == null ? '' : searchTerm) + '%';
        List<Map<String, String>> options = new List<Map<String, String>>();
        for (Product2 p : [
            SELECT Id, Name, ProductCode, Unique_Product_SKU__c, Packaging_Style__c
            FROM Product2
            WHERE IsActive = true
              AND (Name LIKE :key OR ProductCode LIKE :key OR Unique_Product_SKU__c LIKE :key)
            ORDER BY Name ASC
            LIMIT 50
        ]) {
            String code = String.isNotBlank(p.ProductCode) ? p.ProductCode : p.Unique_Product_SKU__c;
            if (String.isBlank(code)) { continue; }
            String displayName = p.Name;
            if (String.isNotBlank(p.Packaging_Style__c)) {
                displayName += ' — ' + p.Packaging_Style__c;
            }
            options.add(new Map<String, String>{ 'id' => p.Id, 'name' => displayName, 'productCode' => code, 'packagingStyle' => p.Packaging_Style__c != null ? p.Packaging_Style__c : '' });
        }
        return options;
    }
}