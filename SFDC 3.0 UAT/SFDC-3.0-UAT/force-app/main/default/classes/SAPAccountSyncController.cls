public class SAPAccountSyncController {

    @AuraEnabled 
    public static SAPResponseWrapper postDataToSAPAccount(Id accId) {
        SAPResponseWrapper result = new SAPResponseWrapper();
        System.debug('The Account Id Is:' +accId);
        if (accId == null) {
            result.responseBody = 'Error: Account ID is null or invalid.';
            result.statusCode = 400;
            return result;
        }
        
        Account acc;
        try {
            List<Account> accounts = [SELECT Id, Name, Record_Type_Name__c, RecordTypeId, City__c, Country__c, AccountNumber, Region__c, Street__c, Zip_Postal_Code__c, Partner_Function_Grouping__c 
                                      FROM Account 
                                      WHERE Id = :accId];
            if (accounts.isEmpty()) {
                throw new QueryException('No Account found with the provided ID.');
            }
            acc = accounts[0];
        } catch (QueryException qe) {
            result.responseBody = 'Error: ' + qe.getMessage();
            result.statusCode = 404;
            return result;
        } catch (Exception e) {
            result.responseBody = 'Error: ' + e.getMessage();
            result.statusCode = 500;
            return result;
        }

        try {
            String accessToken = SAPIntegration.getAccessToken();
            if (String.isEmpty(accessToken)) {
                result.responseBody = 'Error: Access token is null or empty.';
                result.statusCode = 401;  
                return result;
            }

            HttpRequest req = new HttpRequest();
            String endpoint = 'https://pgpfirst-cpi-test-qwv5d3a3.it-cpi021-rt.cfapps.in30.hana.ondemand.com/http/SFDC/CustomerCreate';
            req.setEndpoint(endpoint);
            req.setMethod('POST');
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');

            SAPAccountWrapper accountWrapper = SFtoSAPTransformer.transformAccount(acc);
            String requestBody = JSON.serialize(accountWrapper);
            req.setBody(requestBody);
            system.debug('requestBody is1:'+ requestBody);

            Http http = new Http();
            HttpResponse res = http.send(req);

            result.responseBody = res.getBody();
            result.statusCode = res.getStatusCode();
            AccountResponseHandler.handleSAPResponse(res.getBody(), accId);

        } catch (Exception e) {
            result.responseBody = 'Error: ' + e.getMessage();
            result.statusCode = 500;
        }

        System.debug('Results: ' + result);
         
        System.debug('Response Body: ' + result.responseBody);
        return result;
    }
   // Below method is for only Integration testing.
    @AuraEnabled
      public static SAPResponseWrapper postDataToSAPAccount2(Id accId) {
        SAPResponseWrapper result = new SAPResponseWrapper();
        if (accId == null) {
            result.responseBody = 'Error: Account ID is null or invalid.';
            result.statusCode = 400;  
            return result;
        }
    
        Account acc;
        try {
            acc = [SELECT Id, Name, Record_Type_Name__c, RecordTypeId, City__c, Country__c, AccountNumber, Region__c, Street__c, Zip_Postal_Code__c, Partner_Function_Grouping__c 
                   FROM Account 
                   WHERE Id = :accId 
                   LIMIT 1];
        } catch (Exception e) {
            result.responseBody = 'Error: ' + e.getMessage();
            result.statusCode = 500;
            return result;
        }

        if (acc == null) {
            result.responseBody = 'Error: No Account found with the provided ID.';
            result.statusCode = 404;  
            return result;
        }
        
        try {
            // Get the access token
            String accessToken = SAPIntegration.getAccessToken();
            if (String.isEmpty(accessToken)) {
                result.responseBody = 'Error: Access token is null or empty.';
                result.statusCode = 401;  
                return result;
            }
    
            // Initialize the HTTP request
            HttpRequest req = new HttpRequest();
            String endpoint = 'https://pgpfirst-cpi-test-qwv5d3a3.it-cpi021-rt.cfapps.in30.hana.ondemand.com/http/SFDC/CustomerCreate';
            req.setEndpoint(endpoint);
            req.setMethod('POST');
    
            // Set Bearer token in the Authorization header
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
    
            // Set the request body
            SAPAccountWrapper accountWrapper = SFtoSAPTransformer.transformAccount(acc);
            String requestBody = JSON.serialize(accountWrapper);
            req.setBody(requestBody);
    
            // Send the HTTP request
            Http http = new Http();
            HttpResponse res = http.send(req);
    
            // Capture the response
            result.responseBody = res.getBody();
            result.statusCode = res.getStatusCode();
            
            // Handle SAP response
            AccountResponseHandler.handleSAPResponse(res.getBody(), accId);
            
        } catch (Exception e) {
            // Handle exceptions
            result.responseBody = 'Error: ' + e.getMessage();
            result.statusCode = 500; // Internal Server Error
        }
    
        System.debug('Results: ' + result);
        System.debug('Response Body: ' + result.responseBody);
        return result;
    }
}