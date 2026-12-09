public without sharing class ServiceClass {
    @AuraEnabled(cacheable=true)
    public static void fetchQuotePrice(Id quoteId) {
        if (quoteId == null) {
            throw new AuraHandledException('Quote ID is not provided.through');
        }
        // Implement your logic here
        // For debugging, log the quoteId
        System.debug('Quote ID: ' + quoteId);
    }
}




/*public class ServiceClass {


    // Method to send an HTTP GET request to SAP with Basic Authentication
    public static String getAccessToken() {
        //SAPResponse result = new SAPResponse();
        
        try {
            // Initialize the HTTP request and the URL
            HttpRequest req = new HttpRequest();
            req.setEndpoint('https://pgpfirst-cpi-test-qwv5d3a3.authentication.in30.hana.ondemand.com/oauth/token');
            req.setMethod('POST');
            
            // Set up the Basic Authentication header
            String clientId = 'sb-6f0d2bcb-c9fe-4cb2-a775-d4452f8f4b5a!b15219|it-rt-pgpfirst-cpi-test-qwv5d3a3!b148';
            String clientSecret = '20f4497b-9efc-4984-845a-0f50ea247529$h3lZP2RBVsKTT4wvyoVCuJ8qUYw0tS7Cl2rHJSggGzI=';
            String authHeader = clientId + ':' + clientSecret;
            String encodedAuth = EncodingUtil.base64Encode(Blob.valueOf(authHeader));
            req.setHeader('Authorization', 'Basic ' + encodedAuth);
            req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
            req.setBody('grant_type=client_credentials');
            
            // Send the request
            Http http = new Http();
            HttpResponse res = http.send(req);

            // Capture the response body and status code
            if (res.getStatusCode() == 200) {
                // Parse response to extract the access token
                Map<String, Object> tokenResponse = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                return (String) tokenResponse.get('access_token');
            } else {
                //throw new Exception('Failed to get access token. Status: ' + res.getStatusCode());
                return null;
            }
        } catch (Exception e) {
            // Handle exceptions (e.g., network errors, HTTP errors)
            return null;
        }
        
        //return result;
    }
    
    @AuraEnabled
    public static SAPResponseWrapper postDataToSAP(Id accId) {
        SAPResponseWrapper result = new SAPResponseWrapper();
        Account acc = [SELECT Name, BillingCity, BillingCountry, Phone, Website FROM Account WHERE Id = :accId LIMIT 1];
        try {
            // Get the access token
            String accessToken = getAccessToken();
            if (String.isEmpty(accessToken)) {
                //throw new Exception('Access token is null or empty.');
                result.responseBody = 'Error';
                return result;
            }

            // Initialize the HTTP request
            HttpRequest req = new HttpRequest();
            string endpoint = 'https://pgpfirst-cpi-test-qwv5d3a3.it-cpi021-rt.cfapps.in30.hana.ondemand.com/http/TestSFDC';
            req.setEndpoint(endpoint);
            req.setMethod('POST');
            
            // Set Bearer token in the Authorization header
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            // Set the request body
            //req.setBody(requestBody);
            SAPAccountWrapper accountWrapper = SFtoSAPTransformer.transformAccount(acc);
            String requestBody = JSON.serialize(accountWrapper);
            req.setBody(requestBody);
            
            // Send the HTTP request
            Http http = new Http();
            HttpResponse res = http.send(req);

            // Capture the response
            result.responseBody = res.getBody();
            result.statusCode = res.getStatusCode();
        } catch (Exception e) {
            // Handle exceptions
            result.responseBody = 'Error: ' + e.getMessage();
            result.statusCode = 500; // Internal Server Error
        }
        
        return result;
    }
    @AuraEnabled
    public static SAPResponseWrapper postDataToSAPAccount(Id accId) {
        SAPResponseWrapper result = new SAPResponseWrapper();
        Account acc = [Select Id, Name, Record_Type_Name__c, RecordTypeId, City__c, Country__c, AccountNumber, Region__c, Street__c, Zip_Postal_Code__c, Partner_Function_Grouping__c from Account where id = :accId LIMIT 1];
        try {
            // Get the access token
            String accessToken = getAccessToken();
            if (String.isEmpty(accessToken)) {
                //throw new Exception('Access token is null or empty.');
                result.responseBody = 'Error';
                return result;
            }

            // Initialize the HTTP request
            HttpRequest req = new HttpRequest();
            string endpoint = 'https://pgpfirst-cpi-test-qwv5d3a3.it-cpi021-rt.cfapps.in30.hana.ondemand.com/http/SFDC/CustomerCreate';
            req.setEndpoint(endpoint);
            req.setMethod('POST');
            
            // Set Bearer token in the Authorization header
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            // Set the request body
            //req.setBody(requestBody);
            SAPAccountWrapper accountWrapper = SFtoSAPTransformer.transformAccount(acc);
            String requestBody = JSON.serialize(accountWrapper);
            req.setBody(requestBody);
            
            // Send the HTTP request
            Http http = new Http();
            HttpResponse res = http.send(req);

            // Capture the response
            result.responseBody = res.getBody();
            result.statusCode = res.getStatusCode();
            //AccountResponseHandler.handleSAPResponse(res.getBody(), accId);
        } catch (Exception e) {
            // Handle exceptions
            result.responseBody = 'Error: ' + e.getMessage();
            result.statusCode = 500; // Internal Server Error
        }
        System.debug('Results: '+result);
        System.debug('Response Body: '+ result.responseBody);
        Map<String, Object> wrapperMap = (Map<String, Object>) JSON.deserializeUntyped(result.responseBody);
        AccountResponseHandler.handleSAPResponse(result.responseBody, accId);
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

    Account acc = [SELECT Id, Name, Record_Type_Name__c, RecordTypeId, City__c, Country__c, AccountNumber, Region__c, Street__c, Zip_Postal_Code__c, Partner_Function_Grouping__c 
                   FROM Account 
                   WHERE Id = :accId 
                   LIMIT 1];
    
    if (acc == null) {
        result.responseBody = 'Error: No Account found with the provided ID.';
        result.statusCode = 404;  
        return result;
    }
    
    try {
        // Get the access token
        String accessToken = getAccessToken();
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

    @AuraEnabled
    public static SAPResponseWrapper fetchQuotePrice(Id quoteId) {
        SAPResponseWrapper result = new SAPResponseWrapper();
        //Account acc = [Select Id, Name, RecordTypeId, City__c, Country__c, AccountNumber, Region__c, Street__c, Zip_Postal_Code__c from Account where id = :accId LIMIT 1];
        try {
		String jsonPayload = QuotePriceRequestService.buildRequest(quoteId);
            // Get the access token
            String accessToken = getAccessToken();
            if (String.isEmpty(accessToken)) {
                //throw new Exception('Access token is null or empty.');
                result.responseBody = 'Error';
                return result;
            }

            // Initialize the HTTP request
            HttpRequest req = new HttpRequest();
            string endpoint = '';
            req.setEndpoint(endpoint);
            req.setMethod('POST');
            
            // Set Bearer token in the Authorization header
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            // Set the request body
            //req.setBody(requestBody);
            //SAPAccountWrapper accountWrapper = SFtoSAPTransformer.transformAccount(acc);
            //String requestBody = JSON.serialize(accountWrapper);
            req.setBody(jsonPayload);
            
            // Send the HTTP request
            Http http = new Http();
            HttpResponse res = http.send(req);

            // Capture the response
            result.responseBody = res.getBody();
            result.statusCode = res.getStatusCode();
        } catch (Exception e) {
            // Handle exceptions
            result.responseBody = 'Error: ' + e.getMessage();
            result.statusCode = 500; // Internal Server Error
        }
        
        return result;
    }
    @AuraEnabled
        public static SAPResponseWrapper postOrderToSAP(Id orderId) {
        SAPResponseWrapper result = new SAPResponseWrapper();
    
        try {
            // Fetch the Order record from Salesforce
            Order__c order = [SELECT Id, Order_Type__c, Sales_Org__c,Distribution_Channel__c,Division__c,Sold_To_Name__c,Ship_To_Name__c,Cust_ref_PO__c,Cust_ref_PODate__c,Inco_Terms__c,Inco_Location__c,Payment_Term__c,Opportunity__r.Opportunity_Id__c,Opportunity__r.Name,Shipping_Instructions__c,Selection_for_Shipping__c,Shipping_Mark__c,Notify_Party__c,Marketing_Notes__c,Product_Proposal_Items__c,Additional_Terms__c,Printed_Doc_Notes_External__c,Header_Note_1__c,
                              // Include all other fields that are needed for the payload
                              (SELECT Id, Material__r.Name, Material__r.ProductCode,Plant__c,Customer_Delivery_Date__c,Amount__c,Quality_Level__c,
                               (SELECT Id, Status__c,Amount__c, Due_Date__c, Generation_Date__c 
                                FROM Invoices__r)
                               FROM Order_Line_Items__r)
                              FROM Order__c
                              WHERE Id = :orderId
                              LIMIT 1];
    
            // Populate the OrderWrapper object with the Order data
            OrderWrapper orderData = OrderTransformer.transformOrder(order);
    
            // Get the access token
            String accessToken = getAccessToken();
            if (String.isEmpty(accessToken)) {
                result.responseBody = 'Error: Failed to obtain access token';
                result.statusCode = 401; // Unauthorized
                return result;
            }
    
            // Initialize the HTTP request
            HttpRequest req = new HttpRequest();
            String endpoint = 'https://pgpfirst-cpi-test-qwv5d3a3.it-cpi021-rt.cfapps.in30.hana.ondemand.com/http/SFDC/OpportunityInfoUpdate'; // Replace with actual SAP endpoint
            req.setEndpoint(endpoint);
            req.setMethod('POST');
            
            // Set Bearer token in the Authorization header
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            // Set the request body
            String requestBody = JSON.serialize(orderData);
            result.payload = requestBody;
            req.setBody(requestBody);
            
            // Send the HTTP request
            Http http = new Http();
            HttpResponse res = http.send(req);
    
            // Capture the response
            result.responseBody = res.getBody();
            result.statusCode = res.getStatusCode();
            result.payload = requestBody; // Store the sent payload for reference
        } catch (Exception e) {
            // Handle exceptions
            result.responseBody = 'Error: ' + e.getMessage();
            result.statusCode = 500; // Internal Server Error
        }
        
        return result;
    }

}*/