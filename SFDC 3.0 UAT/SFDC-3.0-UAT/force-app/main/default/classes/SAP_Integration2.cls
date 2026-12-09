public class SAP_Integration2 {
    
    
/*
 * request :   {"I_BILL_NO":"8314003278"}
response  : {"E_RESPONSE":"base64 pdf data"}
Url : https://pgpfirst-cpi-test-qwv5d3a3.it-cpi021-rt.cfapps.in30.hana.ondemand.com/http/qas/SFDC/GenerateInvoice
*/
    @AuraEnabled  // On Demand Invoice generation chnages 
    public static SAPResponseWrapper FetchOnDemandInvoiceCopy(Id InvoiceSAPId) {
        SAPResponseWrapper result = new SAPResponseWrapper();
        
        try {
            // Get the access token
            String accessToken = SAPIntegration.getAccessToken();
            if (String.isEmpty(accessToken)) {
                result.responseBody = 'Error: Failed to obtain access token';
                result.statusCode = 401; // Unauthorized
                return result;
            }
            
            // Initialize the HTTP request
            HttpRequest req = new HttpRequest();
            String endpoint = 'callout:SAP_Endpoint' + '/' + SAPIntegration.apiEndpointMap.get('onDemand_GenerateInvoice').Endpoint_URL__c;
            req.setEndpoint(endpoint);
            req.setMethod('POST');
            
            // Set Bearer token in the Authorization header
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            // Set the request body
            String requestBody = JSON.serialize('{"I_BILL_NO":"'+InvoiceSAPId+'"}');
            result.payload = requestBody;
            req.setBody(requestBody);
            
            // Send the HTTP request
            Http http = new Http();
            HttpResponse res = http.send(req);
            
            // Capture the response
            result.responseBody = res.getBody();
            result.statusCode = res.getStatusCode();
            result.payload = requestBody;
            
        } catch (Exception e) {
            result.responseBody = 'Error: ' + e.getMessage();
            result.statusCode = 500; // Internal Server Error
        }
        return result;
    }
    
}