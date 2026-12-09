// DmsDrawingRetrievalController: Controller for the dmsDrawingRetrieval LWC component.
// Fetches SAP DMS drawing/document files from CPI for a given Product2 record.
// Used on the Product2 record detail page to display and download DMS files with icons.
public with sharing class DmsDrawingRetrievalController {

    // Endpoint developer name in API_Endpoint__mdt for the Drawing Retrieval CPI endpoint
    private static final String ENDPOINT_DEV_NAME = 'Drawing_Retrieval';

    // Fetches DMS drawing documents for a single product from the record page context.
    // Resolves material code via GenericUtility and sends it to CPI DrawingRetrieval endpoint.
    // Returns the full CPI response containing E_DMS_FILES array with file metadata and base64 content.
    @AuraEnabled
    public static SAPResponseWrapper getDrawings(Id productId) {
        SAPResponseWrapper result = new SAPResponseWrapper();

        // Validate that a product ID was provided
        if (productId == null) {
            result.responseBody = 'Error: Product ID is required.';
            result.statusCode = 400;
            result.message = 'Error: Product ID is required.';
            return result;
        }

        // Resolve material code from ProductCode or Unique_Product_SKU__c fallback
        String materialCode = GenericUtility.getMaterialCode(productId);

        // Validate that the product has a material code
        if (String.isBlank(materialCode)) {
            result.responseBody = 'Error: Product not found or has no ProductCode / Unique Product SKU.';
            result.statusCode = 404;
            result.message = 'Error: Product not found or has no ProductCode / Unique Product SKU.';
            return result;
        }

        // Build request payload with the material number for CPI
        Map<String, Object> requestMap = new Map<String, Object>();
        requestMap.put('Material', materialCode);
        String requestBody = JSON.serialize(requestMap);

        // Send POST callout via reusable HttpUtil to the Drawing Retrieval CPI endpoint
        SAPResponseWrapper response = HttpUtil.sendPostRequest(ENDPOINT_DEV_NAME, requestBody);
        System.debug('DmsDrawingRetrieval Request Body: ' + requestBody);
        System.debug('DmsDrawingRetrieval Response Status: ' + response.statusCode);
        System.debug('DmsDrawingRetrieval Response Body: ' + response.responseBody);
        return response;
    }
}