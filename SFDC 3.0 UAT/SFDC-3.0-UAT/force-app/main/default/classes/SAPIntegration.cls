// Sales order creation  : SAPIntegration.postOrderToSAP
// Customer create :  SAPIntegration.postDataToSAPAccount
public class SAPIntegration {
    
    public static Map<String,API_Endpoint__mdt> apiEndpointMap = API_Endpoint__mdt.getAll();
    
    // Method to send an HTTP GET request to SAP with Basic Authentication
    public static String getAccessToken() {
        //SAPResponse result = new SAPResponse();
        
        try {
            // Initialize the HTTP request and the URL
            HttpRequest req = new HttpRequest();
            req.setEndpoint('callout:SAP_Token');
            req.setMethod('POST');
            
            // Set up the Basic Authentication header
            //String clientId = 'sb-6f0d2bcb-c9fe-4cb2-a775-d4452f8f4b5a!b15219|it-rt-pgpfirst-cpi-test-qwv5d3a3!b148';
            //String clientSecret = '20f4497b-9efc-4984-845a-0f50ea247529$h3lZP2RBVsKTT4wvyoVCuJ8qUYw0tS7Cl2rHJSggGzI=';
            //String authHeader = clientId + ':' + clientSecret;
            //String encodedAuth = EncodingUtil.base64Encode(Blob.valueOf(authHeader));
            //req.setHeader('Authorization', 'Basic ' + encodedAuth);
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
        Boolean isInApproval = Approval.isLocked(accId);
        Account acc = [SELECT Name, BillingCity, BillingCountry, Phone, Website,Region_SAP__c FROM Account WHERE Id = :accId AND Approval_Status__c = 'Approved' LIMIT 1];
        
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
                String endPoint = 'callout:SAP_Endpoint'+'/'+apiEndpointMap.get('Customer_create').Endpoint_URL__c;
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
    
    //This method is used for both customer create and update
    @AuraEnabled
    public static SAPResponseWrapper postDataToSAPAccount(Id accId) {
    SAPResponseWrapper result = new SAPResponseWrapper();
    Account acc = [Select Id, Name, Record_Type_Name__c, RecordTypeId, City__c, Country__c, AccountNumber, 
                   Region_SAP__c, Street__c, Zip_Postal_Code__c, Partner_Function_Grouping__c, SAP_Error__c, 
                   GST__c, PAN__c, VAT_ID__c, VAT_Certificate__c, SRI__c, Document_Expiry_Date__c, 
                   Owner.Email, Phone, Mobile__c, BillingCountry, BillingState, BillingCity, BillingStreet, 
                   BillingPostalCode, Address_Line_1__c, Address_Line_2__c, Address_Line_3__c, Region_Code__c,
                   Search_Term_1__c, Customer_EmailId__c,Annual_Volume__c, Category__c,Customer_Name__c,House_Number__c,
                   Line_of_Business__c,Freely_Definable_Attribute_1__c,Freely_Definable_Attribute_2__c,Freely_Definable_Attribute_3__c,
                   Transportation_Zone__c,Tax_Jurisdiction_Code__c,Tax_Identification_Number__c,DPS_Block__c,Storage_term__c,
                   BP_Type__c,Customer_Advance_Data__c,CurrencyIsoCode,Storage_Terms_SAP__c
                   from Account where id = :accId LIMIT 1];

    // NEW: decide create vs update based on whether SAP code already exists

    Boolean isUpdate = false;
    //Boolean isInApproval = true;
    // Query to see if there is any pending approval process for this record ID
    List<ProcessInstance> pendingProcesses = [
        SELECT Id 
        FROM ProcessInstance 
        WHERE TargetObjectId = :accId AND Status = 'Pending' 
        LIMIT 1
    ];

    Boolean isInApproval = !pendingProcesses.isEmpty();
    try {
        if (String.isNotBlank(acc.AccountNumber) && !isInApproval) {
            isUpdate = true;
        }
        String accessToken = getAccessToken();
        if (String.isEmpty(accessToken)) {
            result.responseBody = 'Error';
            result.message = 'Error getting access to SAP';
            return result;
        }
        if (isInApproval) {
            result.responseBody = 'Error';
            result.message = 'Account is Under Approval, You can not sync it';
            return result;
        }

        HttpRequest req = new HttpRequest();
        System.debug('isUpdate---'+isUpdate);
        // NEW: pick the endpoint name based on isUpdate
        String endpointName = isUpdate ? 'Update_customer' : 'Customer_create';
        String endPoint = 'callout:SAP_Endpoint' + '/' + apiEndpointMap.get(endpointName).Endpoint_URL__c;
        req.setEndpoint(endPoint);

        // NEW: some SAP APIs expect PUT/PATCH for updates instead of POST — confirm this with SAP team
        req.setMethod('POST');

        req.setHeader('Authorization', 'Bearer ' + accessToken);
        req.setHeader('Content-Type', 'application/json');

        SAPAccountWrapper accountWrapper = SFtoSAPTransformer.transformAccount(acc);
        String requestBody = JSON.serialize(accountWrapper);
        System.debug('Req JSON:' + requestBody);
        req.setBody(requestBody);

        Http http = new Http();
        HttpResponse res = http.send(req);

        result.responseBody = res.getBody();
        result.statusCode = res.getStatusCode();
        result.message = res.getBody();
    } catch (Exception e) {
        result.responseBody = 'Error: ' + e.getMessage();
        result.statusCode = 500;
        result.message = 'Error: ' + e.getMessage();
    }

    if (result.statusCode == 500) {
        Account upAcc = new Account(Id = acc.Id, SAP_Error__c = result.responseBody);
        update upAcc;
    } else {
        String response = AccountResponseHandler.handleSAPResponse(result.responseBody, accId, isUpdate);
        result.message = response;
    }
    return result;
}
    /****@AuraEnabled
    public static SAPResponseWrapper postDataToSAPAccount(Id accId) {
        SAPResponseWrapper result = new SAPResponseWrapper();
        Account acc = [Select Id, Name, Record_Type_Name__c, RecordTypeId, City__c, Country__c, AccountNumber, Region2__c, Street__c, Zip_Postal_Code__c, Partner_Function_Grouping__c, SAP_Error__c, GST__c, PAN__c, VAT_ID__c, VAT_Certificate__c, SRI__c, Document_Expiry_Date__c, Owner.Email, Phone, Mobile__c, BillingCountry,BillingState,BillingCity,BillingStreet,BillingPostalCode,Address_Line_1__c,Address_Line_2__c,Address_Line_3__c,	Search_Term_1__c,Customer_EmailId__c from Account where id = :accId LIMIT 1];  //Modified for new Address mapping-17/04/25
        try {
            // Get the access token
            String accessToken = getAccessToken();
            if (String.isEmpty(accessToken)) {
                //throw new Exception('Access token is null or empty.');
                result.responseBody = 'Error';
                result.message = 'Error getting access to SAP';
                return result;
            }
            
            // Initialize the HTTP request
            HttpRequest req = new HttpRequest();
            String endPoint = 'callout:SAP_Endpoint'+'/'+apiEndpointMap.get('Customer_create').Endpoint_URL__c;
            req.setEndpoint(endPoint);
            req.setMethod('POST');
            
            // Set Bearer token in the Authorization header
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            // Set the request body
            //req.setBody(requestBody);
            SAPAccountWrapper accountWrapper = SFtoSAPTransformer.transformAccount(acc);
            String requestBody = JSON.serialize(accountWrapper);
            System.debug('Req JSON:'+requestBody);
            req.setBody(requestBody);
            
            // Send the HTTP request
            Http http = new Http();
            HttpResponse res = http.send(req);
            
            // Capture the response
            result.responseBody = res.getBody();
            result.statusCode = res.getStatusCode();
            result.message = res.getBody();
            //AccountResponseHandler.handleSAPResponse(res.getBody(), accId);
        } catch (Exception e) {
            // Handle exceptions
            result.responseBody = 'Error: ' + e.getMessage();
            result.statusCode = 500; // Internal Server Error
            result.message = 'Error: ' + e.getMessage();
        }
        System.debug('Results is: '+result);
        System.debug('Response Body: '+ result.responseBody);
        System.debug('Response Message: '+ result.message);
        if(result.statusCode == 500){
            Account upAcc = new Account(Id = acc.Id, SAP_Error__c = result.responseBody);
            update upAcc;
        }
        else{
            Map<String, Object> wrapperMap = (Map<String, Object>) JSON.deserializeUntyped(result.responseBody);
            String response = AccountResponseHandler.handleSAPResponse(result.responseBody, accId);
            result.message = response;
        }
        return result;
    }*****/
    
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
            String endPoint = 'callout:SAP_Endpoint'+'/'+apiEndpointMap.get('Customer_create').Endpoint_URL__c;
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
        System.debug(quoteId);
        Quote quote = [
            SELECT Sold_to__c, Inco_Term__c, Inco_Location__c
            FROM Quote
            WHERE Id = :quoteId
        ];
        if (String.isBlank(quote.Sold_to__c) || String.isBlank(quote.Inco_Term__c) || String.isBlank(quote.Inco_Location__c)) {
            SAPResponseWrapper result = new SAPResponseWrapper();
            result.responseBody = 'Error';
            result.message = 'Error::: Please provide Sold To, Inco Terms, and Inco Location.';
            return result;
        }
        String response;
        SAPResponseWrapper result = new SAPResponseWrapper();
        try {
            String jsonPayload = QuotePriceRequestService.buildRequest(quoteId);
            System.debug('QuotePayLoad: '+jsonPayload);
            // Get the access token
            String accessToken = getAccessToken();
            if (String.isEmpty(accessToken)) {
                result.responseBody = 'Error';
                result.message = 'Error getting access to SAP';
                return result;
            }
            
            // Initialize the HTTP request
            HttpRequest req = new HttpRequest();
            //string endpoint = 'https://pgpfirst-cpi-test-qwv5d3a3.it-cpi021-rt.cfapps.in30.hana.ondemand.com/http/SFDC/PriceDetermination';
            String endPoint = 'callout:SAP_Endpoint'+'/'+apiEndpointMap.get('Price_Determination').Endpoint_URL__c;
            req.setEndpoint(endPoint);
            req.setMethod('POST');
            
            // Set Bearer token in the Authorization header
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            req.setBody(jsonPayload);
            
            // Send the HTTP request
            Http http = new Http();
            HttpResponse res = http.send(req);
            
            System.debug('Response Body:' + res.getBody());
            System.debug('Response Status Code:' + res.getStatusCode());
            // Capture the response
            result.responseBody = res.getBody();
            result.statusCode = res.getStatusCode();
            result.message = res.getBody();
            //Update the QuoteLinesBaes on response
            //QuotePriceResponseHandler.updateQliPrice(result.responseBody);
        } catch (Exception e) {
            // Handle exceptions
            result.responseBody = 'Error: ' + e.getMessage();
            result.statusCode = 500; // Internal Server Error
            result.message = 'Error: ' + e.getMessage();
        }
        system.debug('Result Is:'+ result);
        system.debug('responseBody Is:'+ result.responseBody);
        If(result.statusCode != 500){
            String responseText = QuotePriceResponseHandler.updateQliPrice(result.responseBody);
            result.message = responseText;
        }
        
        return result;
    }
    
    /*  Sales order creation  : SAPIntegration.postOrderToSAP*/
    @AuraEnabled
    public static SAPResponseWrapper postOrderToSAP(Id orderId) {
        SAPResponseWrapper result = new SAPResponseWrapper();
        Order__c order ;
        List<Order_Line_Item__c> sentLines = new List<Order_Line_Item__c>();
        
        try {
            // Fetch the Order record from Salesforce
            List<Order__c> orders = [SELECT Id,Retry_Count__c,Contract_Order__c,Order_Amount__c,Order_Quantity__c,	SO_Reference_Id__c, Order_Type__c, Sales_Org__c,Distribution_Channel__c,Division__c,Sold_To_Party__c,Ship_To_Party__c,Cust_ref_PO__c,Cust_ref_PODate__c,Inco_Terms__c,Inco_Location__c,Payment_Term__c,Opportunity__r.Opportunity_Id__c,Opportunity__r.Name,Shipping_Instructions__c,Selection_for_Shipping__c,Shipping_Mark__c,Notify_Party__c,Marketing_Notes__c,Product_Proposal_Items__c,Additional_Terms__c,Printed_Doc_Notes_External__c,Header_Note_1__c,
                                     // Include all other fields that are needed for the payload
                                     (SELECT Id, Material__r.Name, Material__r.ProductCode,Plant__c,Storage_Location__c,Customer_Delivery_Date__c,Amount__c,Quality_Level__c,
                                      Quantity__c
                                      //(SELECT Id, Status__c,Amount__c, Due_Date__c, Generation_Date__c 
                                      //FROM Invoices__r)
                                      FROM Order_Line_Items__r)
                                     FROM Order__c
                                     WHERE Id = :orderId
                                     LIMIT 1];
            
            if (!orders.isEmpty()) {
                order = orders[0];
            } else {
                // Handle the case where the Order__c record is not found
                result.responseBody = 'Error: Order not found';
                result.statusCode = 404; // Not Found
                return result;
            }
            // Populate the OrderWrapper object with the Order data
            OrderWrapper orderData = OrderTransformer.transformOrder(order);
            
            // Get the access token
            String accessToken = getAccessToken();
            String responseStr='';
            if (String.isEmpty(accessToken)) {
                result.responseBody = 'Error: Failed to obtain access token';
                result.statusCode = 401; // Unauthorized
                // return result;
            }else{
                
                // Initialize the HTTP request
                HttpRequest req = new HttpRequest();
                String endPoint = 'callout:SAP_Endpoint'+'/'+apiEndpointMap.get('SO_creation').Endpoint_URL__c; // Replace with actual SAP endpoint
                System.debug('Endpoint::::'+endPoint);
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
                System.debug('Response:::'+result.responseBody);
               	SoResponseWrapper.eReturnWrapper responseBodyWrap = (SoResponseWrapper.eReturnWrapper) JSON.deserialize(res.getBody().toString(), SoResponseWrapper.eReturnWrapper.class);
                responseStr = responseBodyWrap.E_RETURN.MESSAGE;
                result.statusCode = res.getStatusCode();
                result.payload = requestBody; // Store the sent payload for reference
            }   
            if (result.statusCode == 200 && responseStr == IntegrationSetup.ORDER_SUCCESS_RESPONSE) {
                order.Status__c = IntegrationSetup.ORDER_SUCCESS_STATUS;               
                for (Order_Line_Item__c oli : order.Order_Line_Items__r) {
                    sentLines.add(new Order_Line_Item__c(Id = oli.Id, Sent_to_SAP__c = true));
                }
            }else{
                order.Retry_Count__c+=1;               
            }
        } catch (Exception e) {
            // Handle exceptions
            result.responseBody = 'Error: ' + e.getMessage();
            System.debug('Response:::'+result.responseBody);
            result.statusCode = 500; // Internal Server Error
            
            order.Retry_Count__c +=1;
        }
        update order;
        // SAP already has the order here, so a failed flag is logged and must not report the sync as failed
        try {
            update sentLines;
        } catch (Exception e) {
            ExceptionLogger.logException(e);
        }
        return result;
    }
    
     @AuraEnabled
    public static SAPResponseWrapper postNpdToSap(Id opportunityId) {
        SAPResponseWrapper result = new SAPResponseWrapper();
        
        try {
            // Check if the opportunity has blank fields; name only the ones that are missing
            String missingFieldsMessage = getNpdSyncMissingFieldsMessage(
                [SELECT Sales_Org__c, Division__c, Ship_to_Party__c FROM Opportunity WHERE Id = :opportunityId LIMIT 1]
            );
            if (missingFieldsMessage != null) {
                result.responseBody = missingFieldsMessage;
                result.statusCode = 400; // Bad Request
                return result;
            }

            // Fetch the Opportunity record from Salesforce
            Opportunity opp = [SELECT Id, Sales_Org__c, Account.AccountNumber, Division__c, Ship_to_Party__r.AccountNumber,Opportunity_id__c
                               FROM Opportunity
                               WHERE Id = :opportunityId
                               LIMIT 1];
            
            // Proceed with the existing logic if opportunity is valid
            NpdWrapper wrapper = NdpTransformer.transformNdp(opp);
            System.debug('JSON:::' + JSON.serialize(wrapper));
            
            // Get the access token
            String accessToken = getAccessToken();
            if (String.isEmpty(accessToken)) {
                result.responseBody = 'Error: Failed to obtain access token';
                result.statusCode = 401; // Unauthorized
                return result;
            }
            
            // Initialize the HTTP request
            HttpRequest req = new HttpRequest();
            String endpoint = 'callout:SAP_Endpoint' + '/' + apiEndpointMap.get('NDP_Creation').Endpoint_URL__c;
            req.setEndpoint(endpoint);
            req.setMethod('POST');
            
            // Set Bearer token in the Authorization header
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            // Set the request body
            String requestBody = JSON.serialize(wrapper);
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
    
    // Method to check if required fields on Opportunity are blank
   /* private static Boolean checkOpportunityFields(Id opportunityId) {
        List<Opportunity> oppList = [SELECT Id FROM Opportunity 
                                     WHERE Id = :opportunityId 
                                     AND (Sales_Org__c = '' OR Division__c = '' OR Ship_to_Party__c = '')];
        return !oppList.isEmpty();
    }*/
    
    Public static Boolean getOpportunityDetais(Id opportunityId){
         List<Opportunity> oppList = [SELECT Id FROM Opportunity 
                                     WHERE Id = :opportunityId 
                                     AND (Sales_Org__c = '' OR Division__c = '' OR Ship_to_Party__c = '')];
        
        if(oppList.isEmpty()){
            return true;
        }
        return false;
    }

    // NPD Sync needs Sales Org, Division and Ship to Party. Returns a message naming the blank ones, or null if all are filled.
    @TestVisible
    private static String getNpdSyncMissingFieldsMessage(Opportunity opp) {
        List<String> missing = new List<String>();
        for (Schema.SObjectField field : new List<Schema.SObjectField>{
                Opportunity.Sales_Org__c, Opportunity.Division__c, Opportunity.Ship_to_Party__c }) {
            if (String.isBlank(String.valueOf(opp.get(field)))) {
                missing.add(field.getDescribe().getLabel());
            }
        }
        if (missing.isEmpty()) {
            return null;
        }
        String last = missing.remove(missing.size() - 1);
        String fieldList = missing.isEmpty() ? last : String.join(missing, ', ') + ' and ' + last;
        return 'Fill in ' + fieldList + ' before syncing to SAP.';
    }
    
    /*
* request :   {"I_BILL_NO":"8314003278"}    ////"{\"I_BILL_NO\":\"8314003278\"}"
response  : {"E_RESPONSE":"base64 pdf data"}
Url : https://pgpfirst-cpi-test-qwv5d3a3.it-cpi021-rt.cfapps.in30.hana.ondemand.com/http/qas/SFDC/GenerateInvoice

*/
    @AuraEnabled  // On Demand Invoice generation chnages 
    public static SAPResponseWrapper FetchOnDemandInvoiceCopy(Id InvoiceId) {
        
        SAPResponseWrapper result = new SAPResponseWrapper();
        IntgMsg__c intMsg = new IntgMsg__c();  
        try {
            //String InvoiceSAPId= ([Select Invoice_No__c  from Dispatch__c  where id=:InvoiceId limit 1]).Invoice_No__c ;
            Dispatch__c disp= ([Select Invoice_No__c  from Dispatch__c  where id=:InvoiceId limit 1]);
            
            String InvoiceSAPId = disp.Invoice_No__c;
            // IntegrationSetup.checkMandatoryFields is not in DEV, so only the Invoice No is checked
            if (String.isEmpty(InvoiceSAPId)) {
                result.responseBody = 'Error: Invoice Number cannot be Blank';
                result.statusCode = 400;
                IntegrationLogger.logIntegration(null,null,result.responseBody,'Sync',false,true,'SAPIntegration.FetchOnDemandInvoiceCopy',false,'Dispatch',null,'Exception','Failure');
                return result;
            }
            
            // Get the access token
            String accessToken = SAPIntegration.getAccessToken();
            if (String.isEmpty(accessToken)) {
                result.responseBody = 'Error: Failed to obtain access token';
                result.statusCode = 401; // Unauthorized
                
                IntegrationLogger.logIntegration(null,null,result.responseBody,'Sync',false,true,'SAPIntegration.FetchOnDemandInvoiceCopy',false,'Dispatch',null,'Exception','Failure');
                //return result;
            }
            
            // Initialize the HTTP request
            HttpRequest req = new HttpRequest();
            String endpoint = 'callout:SAP_Endpoint' + '/' + SAPIntegration.apiEndpointMap.get('onDemand_GenerateInvoice').Endpoint_URL__c;
            req.setEndpoint(endpoint);
            req.setMethod('GET');
            
            // Set Bearer token in the Authorization header
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            
            // Set the request body
             JSONGenerator gen = JSON.createGenerator(true);
            gen.writeStartObject();
            gen.writeStringField('I_BILL_NO', InvoiceSAPId);
            gen.writeEndObject();
            
            String jsonStr = gen.getAsString();
            result.payload = jsonStr;
            req.setBody(jsonStr);
            
            // Send the HTTP request
            Http http = new Http();
            HttpResponse response = http.send(req);
            
            // Capture the response
            result.statusCode = response.getStatusCode();
            result.payload = jsonStr;
            
            
            // Step 2: Parse response to extract base64 PDF data
            String responseBody = response.getBody();
            
            intMsg = IntegrationLogger.logIntegration(null,jsonStr,responseBody,'Sync',false,true,'SAPIntegration.FetchOnDemandInvoiceCopy',false,'Dispatch',null,'In Progress',null);
            intMsg.APIStatus__c='Success';
            intMsg.Status__c='Processed';
            
            Map<String, Object> responseMap = (Map<String, Object>) JSON.deserializeUntyped(responseBody);
            String base64PdfData = (String) responseMap.get('E_RESPONSE');
            system.debug('base64PdfData size'+base64PdfData.length());
            if (base64PdfData.length() == 0 ) {
                result.responseBody = 'Error: No Invoice copy found for Invoice No '+InvoiceSAPId;
                
                intMsg.APIStatus__c='Failure';
            	intMsg.Status__c='Exception';
                intMsg.Resp__c = result.responseBody;
                integrationLogger.updateIntegrationLog(intMsg);
                
                //return result;
            }else{
                result.responseBody = 'Info: Invoice Copy Fetched Successfully for '+InvoiceSAPId;
                intMsg.Resp__c = result.responseBody;
            }
            
            // Step 3: Create Attachment record
            Attachment attachment = new Attachment();
            attachment.ParentId = InvoiceId; // Set to the ID of the record you want to attach this file to
            attachment.Name = InvoiceSAPId+'_InvoiceCopy.pdf'; // Name of the attachment
            attachment.Body = EncodingUtil.base64Decode(base64PdfData);
            attachment.ContentType = 'application/pdf';
            
            // Insert the attachment
            insert attachment;
            
            
            
        } catch (Exception e) {
            result.responseBody = 'Error: ' + e.getMessage();
            result.statusCode = 500; // Internal Server Error
            
            IntegrationLogger.logIntegration(null,null,result.responseBody ,'Sync',false,true,'SAPIntegration.FetchOnDemandInvoiceCopy',false,'Dispatch',null,'Exception','Failure');
        }
        
        //update integration log
            integrationLogger.updateIntegrationLog(intMsg);
        return result;
    }
}