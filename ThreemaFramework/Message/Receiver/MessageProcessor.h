#import <Foundation/Foundation.h>
#import "AbstractMessage.h"
#import "MessageProcessorDelegate.h"
    
@class BoxedMessage;
@class ConversationEntity;
@class ContactEntity;
@protocol ContactStoreProtocol;
@protocol MyIdentityStoreProtocol;
@protocol ServerConnectorProtocol;
@protocol UserSettingsProtocol;

@interface MessageProcessor : NSObject

- (instancetype)init NS_UNAVAILABLE;

/**
 @param messageProcessorDelegate: Progress information of message processing
 @param groupManager: Must implement GroupManagerProtocolObjc, is NSObject because GroupManager is implemented in Swift (circularity #import not possible)
 @param entityManager: Must be an EntityManager, is NSObject because EntityManager is implemented in Swift (circularity #import not possible)
 @param fsmp: Must be an ForwardSecurityMessageProcessor, is NSObject because ForwardSecurityMessageProcessor is implemented in Swift (circularity #import not possible)
 @param nonceGuard: Must be an id<NonceGuardProtocolObjc>, is NSObject because NonceGuard is implemented in Swift (circularity #import not
 @param myIdentityStore: Identity of the user
 @param userSettings: User settings
 @param contactStore: Contact store to update contacts of incoming messages
 @param serverConnector: Server connector for blob downloads
*/
- (instancetype)initWith:(id<MessageProcessorDelegate>)messageProcessorDelegate groupManager:(NSObject *)groupManagerObject entityManager:(NSObject *)entityManagerObject fsmp:(NSObject *)fsmp nonceGuard:(NSObject *)nonceGuardObject myIdentityStore:(id<MyIdentityStoreProtocol>)myIdentityStore userSettings:(id<UserSettingsProtocol>)userSettings contactStore:(id<ContactStoreProtocol>)contactStore serverConnector:(id<ServerConnectorProtocol>)serverConnector;

/**
 Process incoming message.

 @param boxedMessage: Incoming Boxed Message
 @param receivedAfterInitialQueueSend: True indicates the message was received before chat server message queue is dry (abstract message will be marked with this flag, to control in app notification)
 @param maxBytesToDecrypt: Max. size in bytes of message to decrypt (will be used is not enough memory available), 0 for no limit
 @param timeoutDownloadThumbnail: Timeout in seconds for downloading thumbnail, set to zero for no timeout
 @param onCompletion: Returns processed message and optional FS message info, if message is null it's NOT processed
 @param onError: Returns a error and FS message info if it was an FS message and processing failed after removing the FS layer
*/
- (void)processIncomingBoxedMessage:(BoxedMessage*)boxedMessage receivedAfterInitialQueueSend:(BOOL)receivedAfterInitialQueueSend maxBytesToDecrypt:(int)maxBytesToDecrypt timeoutDownloadThumbnail:(int)timeoutDownloadThumbnail onCompletion:(nonnull void (^)(AbstractMessage * _Nullable message, id _Nullable fsMessageInfo))onCompletion onError:(nonnull void (^)(NSError * _Nonnull error, id _Nullable fsMessageInfo))onError;

@end
