// HttpUtil: Reusable utility class for SAP/CPI HTTP callouts.
// Centralizes token retrieval, request building, and response handling to eliminate duplicate callout boilerplate.
// Used by ProductStockSearchController and can be adopted by SAPIntegration, SAPAccountSyncController, etc.
public class HttpUtil {
    
    private static Map<String, API_Endpoint__mdt> apiEndpointMap = API_Endpoint__mdt.getAll();
    
    // Builds the full CPI endpoint URL by combining the SAP Named Credential with the API_Endpoint__mdt path suffix
    public static String buildEndpoint(String endpointDevName) {
        API_Endpoint__mdt endpointMdt = apiEndpointMap.get(endpointDevName);
        if (endpointMdt == null) {
            throw new CalloutException('API_Endpoint__mdt record not found: ' + endpointDevName);
        }
        return 'callout:SAP_Endpoint' + '/' + endpointMdt.Endpoint_URL__c;
    }
    
    // Sends a POST request to CPI/SAP with Bearer token auth. Handles token retrieval, request setup, and response capture.
    // Parameters: endpointDevName - DeveloperName of the API_Endpoint__mdt record, requestBody - JSON string payload
    // Returns: SAPResponseWrapper with responseBody, statusCode, message, and payload
    public static SAPResponseWrapper sendPostRequest(String endpointDevName, String requestBody) {
        SAPResponseWrapper result = new SAPResponseWrapper();
        result.payload = requestBody;
        
        try {
            // Retrieve OAuth token from SAP Token Named Credential
            String accessToken = SAPIntegration.getAccessToken();
            if (String.isEmpty(accessToken)) {
                result.responseBody = 'Error';
                result.statusCode = 401;
                result.message = 'Error getting access to SAP';
                return result;
            }
            
            // Build and configure the HTTP request
            HttpRequest req = new HttpRequest();
            req.setEndpoint(buildEndpoint(endpointDevName));
            req.setMethod('POST');
            req.setTimeout(120000);
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            req.setBody(requestBody);
            
            // Execute callout and capture response
            Http http = new Http();
            HttpResponse res = http.send(req);
            
            System.debug('HttpUtil Request Payload: ' + requestBody);
            System.debug('HttpUtil Response Status: ' + res.getStatusCode());
            System.debug('HttpUtil Response Body: ' + res.getBody());
            
            result.responseBody = res.getBody();
            result.statusCode = res.getStatusCode();
            result.message = res.getBody();
        } catch (Exception e) {
            // Catch network errors, timeout, or unexpected exceptions
            result.responseBody = 'Error: ' + e.getMessage();
            result.statusCode = 500;
            result.message = 'Error: ' + e.getMessage();
        }
        
        return result;
    }
}