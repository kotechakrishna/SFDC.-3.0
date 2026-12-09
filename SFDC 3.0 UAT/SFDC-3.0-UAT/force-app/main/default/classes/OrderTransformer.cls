public class OrderTransformer {
    public static OrderWrapper transformOrder(Order__c order) {
        
        OrderWrapper wrapper = new OrderWrapper();
        wrapper.Order = new OrderWrapper.Order();
        
        // Populate OrderDetails
        wrapper.Order.OrderDetails = new OrderWrapper.OrderDetailsWrapper();        
        wrapper.Order.OrderDetails.Order_type = order.Order_Type__c;
        wrapper.Order.OrderDetails.Sales_org = order.Sales_Org__c;
        wrapper.Order.OrderDetails.Dist_channel = order.Distribution_Channel__c;
        wrapper.Order.OrderDetails.Division = order.Division__c;
        wrapper.Order.OrderDetails.Cust_ref_PO = order.Cust_ref_PO__c != null ? order.Cust_ref_PO__c : null;
        wrapper.Order.OrderDetails.Cust_ref_PODate = order.Cust_ref_PODate__c;
        wrapper.Order.OrderDetails.Inco = order.Inco_Terms__c;
        wrapper.Order.OrderDetails.IncoLoc = order.Inco_Location__c;
        wrapper.Order.OrderDetails.Payment_Term = order.Payment_Term__c;
        wrapper.Order.OrderDetails.Order_Id = order.Id;
        wrapper.Order.OrderDetails.Quantity = order.Order_Quantity__c;
        wrapper.Order.OrderDetails.Amount = order.Order_Amount__c;
        wrapper.Order.OrderDetails.SO_ref_Id = order.SO_Reference_Id__c;
        wrapper.Order.OrderDetails.Shipping_Instructions = order.Shipping_Instructions__c;
        wrapper.Order.OrderDetails.Selection_for_Shipping = order.Selection_for_Shipping__c;
        wrapper.Order.OrderDetails.Shipping_Mark = order.Shipping_Mark__c;
        wrapper.Order.OrderDetails.Notify_Party = order.Notify_Party__c;
        wrapper.Order.OrderDetails.Marketing_Notes = order.Marketing_Notes__c;
        wrapper.Order.OrderDetails.Product_Proposal_Items = order.Product_Proposal_Items__c;
        wrapper.Order.OrderDetails.Additional_Terms = order.Additional_Terms__c;
        wrapper.Order.OrderDetails.Printed_Doc_Notes_External = order.Printed_Doc_Notes_External__c;
        wrapper.Order.OrderDetails.Header_Note_1 = order.Header_Note_1__c;

        List<ContentDocumentLink> orderAttachments = [
            SELECT Id, ContentDocument.LatestPublishedVersionId, ContentDocument.FileType, ContentDocument.ContentSize, ContentDocument.Title
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :order.Id
            AND ContentDocument.LatestPublishedVersion.ContentSize != NULL
            AND ContentDocument.FileType IN ('PDF', 'XLSX', 'DOCX', 'PPTX')
            AND ContentDocument.ContentSize <= :Integer.valueOf(AccountSapSyncCheck.MAX_FILE_BYTES)
            ORDER BY ContentDocument.LastModifiedDate DESC
            LIMIT 1
        ];

        if (!orderAttachments.isEmpty()) {
            ContentVersion contentVersion = [
                SELECT VersionData, FileExtension
                FROM ContentVersion
                WHERE Id = :orderAttachments[0].ContentDocument.LatestPublishedVersionId
                AND IsLatest = true
                LIMIT 1
            ];

            wrapper.Order.OrderDetails.Attachment = new OrderWrapper.AttachmentWrapper();
            wrapper.Order.OrderDetails.Attachment.File_Name = orderAttachments[0].ContentDocument.Title;
            wrapper.Order.OrderDetails.Attachment.File_Base64 = EncodingUtil.base64Encode(contentVersion.VersionData);
            String fileExtension = contentVersion.FileExtension.toLowerCase();
            if (fileExtension.length() > 10) {
                fileExtension = fileExtension.substring(0, 10);
            }
            wrapper.Order.OrderDetails.Attachment.File_Type = fileExtension;
        }
        
        
        
        // Populate OrderLineItems
        wrapper.Order.OrderLineItems = new List<OrderWrapper.OrderLineItemWrapper>();
        
        // Fetch associated Order Line Items
        List<Order_Line_Item__c> lineItems = [
            SELECT Id, Plant__c, Storage_Location__c, Customer_Delivery_Date__c, Amount__c,Quality_Level__c, 
            Material__r.Name, Material__r.ProductCode, Quantity__c , Order__r.Opportunity__r.Id,Order__r.Contract_Order__r.Id,Order__r.Sold_to_Party__r.AccountNumber,Order__r.Ship_to_Party__r.AccountNumber,Order__r.Contract_Order__r.SO_Reference_Id__c,Order__r.Opportunity__r.Opportunity_Id__c,Order__r.Opportunity__r.Name
            FROM Order_Line_Item__c 
            WHERE Order__c = :order.Id
            ORDER BY CreatedDate, Id
        ];
        
        //assigning opp code
        
        wrapper.Order.OrderDetails.Opp_Code =lineitems.size()>0 && lineitems[0].Order__r != null && lineitems[0].Order__r.Opportunity__r!= null ? lineitems[0].Order__r.Opportunity__r.Opportunity_Id__c : null ;
        System.debug('Opportunity:::'+ lineitems[0].Order__r.Opportunity__r.Opportunity_Id__c);
        wrapper.Order.OrderDetails.Opp_Id = lineitems.size()>0 && lineitems[0].Order__r != null && lineitems[0].Order__r.Opportunity__r!= null ? lineitems[0].Order__r.Opportunity__r.Id : null ;
        System.debug('Opportunity:::'+ lineitems[0].Order__r.Opportunity__r.Opportunity_Id__c);
        wrapper.Order.OrderDetails.Opp_Name = lineitems.size() !=0 && lineitems[0].Order__r!= null && lineitems[0].Order__r.Opportunity__r!= null ? lineitems[0].Order__r.Opportunity__r.name : null ;
        System.debug('Fetched Order Line Items Count: ' + lineItems.size()); // Debugging line
        wrapper.Order.OrderDetails.Parent_Ord_Id = lineitems.size() !=0 && lineitems[0].Order__r!= null && lineitems[0].Order__r.Contract_Order__r!= null ? lineitems[0].Order__r.Contract_Order__r.Id : null ;
        wrapper.Order.OrderDetails.Parent_SO_ref_Id = lineitems.size() !=0 && lineitems[0].Order__r!= null && lineitems[0].Order__r.Contract_Order__r!= null ? lineitems[0].Order__r.Contract_Order__r.SO_Reference_Id__c : null ;
        wrapper.Order.OrderDetails.Sold_to = lineitems.size() !=0 && lineitems[0].Order__r!= null && lineitems[0].Order__r.Sold_to_Party__r!= null ? lineitems[0].Order__r.Sold_to_Party__r.AccountNumber : null ;
        wrapper.Order.OrderDetails.Ship_to = lineitems.size() !=0 && lineitems[0].Order__r!= null && lineitems[0].Order__r.Ship_to_Party__r!= null ? lineitems[0].Order__r.Ship_to_Party__r.AccountNumber : null ;
        
        Integer posnr = 0;
        for (Order_Line_Item__c lineItem : lineItems) { 
            OrderWrapper.OrderLineItemWrapper lineItemWrapper = new OrderWrapper.OrderLineItemWrapper();
            lineItemWrapper.Plant = lineItem.Plant__c;
            lineItemWrapper.Stor_loc = lineItem.Storage_Location__c != null ? lineItem.Storage_Location__c : 'FG01';
            lineItemWrapper.Sch_date = lineItem.Customer_Delivery_Date__c;
            lineItemWrapper.Amount = lineItem.Amount__c;
            lineItemWrapper.POSNR = posnr += 10;
            lineItemWrapper.Qual_level = lineItem.Quality_Level__c;
            lineItemWrapper.Qty = lineItem.Quantity__c != null ? (lineItem.Quantity__c):0 ;
            lineItemWrapper.OLI_Id = lineItem.Id;
            lineItemWrapper.Material = new OrderWrapper.ProductWrapper();
            lineItemWrapper.Material.Product_Name = lineItem.Material__r != null ? lineItem.Material__r.Name : null;
            lineItemWrapper.Material.Product_Code = lineItem.Material__r != null ? lineItem.Material__r.ProductCode : null;
            lineItemWrapper.Opp_Code = lineItem.Order__r != null && lineItem.Order__r.Opportunity__r!= null ? lineItem.Order__r.Opportunity__r.Opportunity_Id__c : null ;
            wrapper.Order.OrderLineItems.add(lineItemWrapper);
        }
        
        
        return wrapper;
        
        
    }
    public static String getOrderJson(Order__c order) {
        OrderWrapper orderWrapper = transformOrder(order);
        System.debug('JSON:::' +JSON.serialize(orderWrapper));
        return JSON.serialize(orderWrapper);
        
    }
}