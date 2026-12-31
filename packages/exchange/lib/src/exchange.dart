import 'dart:async';

import 'package:bbx_api/bbx_api.dart'
    show Bbx, BbxCredentialUnavailableFailure, BbxTimeouts;
import 'package:primitives/primitives.dart';
import 'package:meta/meta.dart';
import 'package:preferences/preferences.dart';

import 'data/bbx_api_account_repository.dart';
import 'data/bbx_api_exchange_recipient_repository.dart';
import 'data/bbx_api_funding_rails.dart';
import 'data/bbx_api_kyc_repository.dart';
import 'data/bbx_api_limit_order_repository.dart';
import 'data/bbx_api_notification_datasource.dart';
import 'data/bbx_api_order_stats_repository.dart';
import 'data/bbx_api_order_repository.dart';
import 'data/bbx_api_support_chat_repository.dart';
import 'data/bbx_api_user_repository.dart';
import 'data/bbx_api_virtual_iban_repository.dart';
import 'data/exchange_call_classifier.dart';
import 'data/exchange_notification_service.dart';
import 'data/exchange_kyc_configuration_repository.dart';
import 'data/exchange_order_cache_coordinator.dart';
import 'data/pending_orders.dart';
import 'data/storage/exchange_account_fingerprint.dart';
import 'data/storage/exchange_credential_storage.dart';
import 'data/storage/exchange_order_cache_storage.dart';
import 'domain/entities/announcement.dart';
import 'domain/entities/btc_network.dart';
import 'domain/entities/confidential_sepa_availability.dart';
import 'domain/entities/default_wallet.dart';
import 'domain/entities/limit_order.dart';
import 'domain/entities/notification_message.dart';
import 'domain/entities/order_stats.dart';
import 'domain/entities/support_chat_message.dart';
import 'domain/entities/support_chat_message_attachment.dart';
import 'domain/entities/user_summary.dart';
import 'domain/entities/virtual_iban.dart';
import 'domain/exchange_access.dart';
import 'domain/exchange_availability.dart';
import 'domain/exchange_basic_auth.dart';
import 'domain/exchange_account_deletion_outcome.dart';
import 'domain/exchange_call_result.dart';
import 'domain/exchange_environment.dart';
import 'domain/exchange_failure.dart';
import 'domain/exchange_funding.dart';
import 'domain/exchange_kyc_configuration.dart';
import 'domain/exchange_limit_orders.dart';
import 'domain/exchange_orders.dart';
import 'domain/exchange_virtual_ibans.dart';
import 'domain/exchange_write_gate.dart';
import 'setup/exchange_access_lifecycle.dart';
import 'recipients/exchange_recipients.dart';
import 'session/complete_exchange_authentication_usecase.dart';
import 'session/exchange_auth_repository_impl.dart';
import 'session/exchange_web_auth_datasource.dart';
import 'session/expire_exchange_session_usecase.dart';
import 'session/get_exchange_account_usecase.dart';
import 'session/get_exchange_announcements_usecase.dart';
import 'session/get_exchange_web_settings_usecase.dart';
import 'session/update_exchange_preferences.dart';
import 'domain/exchange_preferences_patch.dart';
import 'session/watch_exchange_wallet_shortcut.dart';
import 'session/watch_exchange_notifications_usecase.dart';
import 'session/watch_exchange_trading_visibility.dart';

typedef _SaveUserPreference = Future<Result<void, ExchangeFailure>> Function(
  ExchangeEnvironment environment, {
  String? language,
  String? currency,
  bool? dcaEnabled,
  String? autoBuyEnabled,
  bool? emailNotificationsEnabled,
});
typedef _DefaultWalletOperations = ({
  Future<Result<DefaultWallets, ExchangeFailure>> Function() get,
  Future<ExchangeWrite<DefaultWallet>> Function({
    required BtcNetwork walletType,
    required String address,
    String? existingRecipientId,
  })
  save,
  Future<ExchangeWrite<void>> Function({
    required String recipientId,
    required BtcNetwork walletType,
    required String address,
  })
  delete,
});
typedef ExchangeSessionReader =
    Future<
      Result<
        ({ExchangeEnvironment environment, int epoch, String? apiKey}),
        ExchangeFailure
      >
    >
    Function();

typedef ExchangeChatOperations = ({
  Future<Result<List<SupportChatMessage>, ExchangeFailure>> Function({
    int? page,
    int? pageSize,
  })
  getMessages,
  Future<Result<void, ExchangeFailure>> Function({
    required String text,
    List<SupportChatMessageAttachment>? attachments,
  })
  sendMessage,
  Future<Result<SupportChatMessageAttachment, ExchangeFailure>> Function(String)
  getAttachment,
  Future<ExchangeRead<int>> Function(ExchangeSession) getUnreadCount,
  Future<ExchangeWrite<void>> Function(ExchangeSession) markAllRead,
});

typedef ExchangeNotificationBindings = ({
  Future<Result<String?, Failure>> Function({
    required ExchangeEnvironment environment,
  })
  readKey,
});

typedef ExchangeNotificationOperations = ({
  Stream<Result<NotificationMessage, ExchangeFailure>> Function() messages,
  Future<Result<void, ExchangeFailure>> Function(ExchangeEnvironment) connect,
  Future<Result<void, ExchangeFailure>> Function(ExchangeEnvironment) reconnect,
  void Function() disconnect,
  Future<void> Function() close,
});

typedef ExchangeWebAuthEndpoints = ({Uri mainnet, Uri testnet, Uri? regtest});

enum _CompletionCheck { none, read, write }

/// Bull Bitcoin exchange capabilities.
final class Exchange {
  final Future<Result<bool, ExchangeFailure>> Function() _hasPendingOrders;
  final Future<Result<OrderStatistics, ExchangeFailure>> Function()
  _getOrderStats;
  final Future<Result<void, ExchangeFailure>> Function({
    required List<int> fileBytes,
    required String fileName,
  })
  _uploadKycDocument;
  final Future<Result<UserSummary, ExchangeFailure>> Function(
    ExchangeEnvironment,
  )
  _getAccount;
  final Future<Result<UserSummary, ExchangeFailure>> Function(
    ExchangeEnvironment?,
  )
  _getUserSummary;
  final Future<Result<List<Announcement>, ExchangeFailure>> Function(
    ExchangeEnvironment,
  )
  _listAnnouncements;
  final _SaveUserPreference _saveUserPreference;
  final _DefaultWalletOperations _defaultWallets;
  final ExchangeOrders Function(ExchangeEnvironment) _orders;
  final ExchangeChatOperations _chat;
  final Future<Result<void, ExchangeFailure>> Function(ExchangeSession)
  _requestAccountDeletion;
  final ExchangeNotificationOperations _notifications;
  final ExchangeLimitOrders limitOrders;
  final ExchangeFunding funding;
  final ExchangeVirtualIbans virtualIbans;
  final ExchangeKycConfigurationRepository? _kyc;
  final Future<Result<ConfidentialSepaAvailability, ExchangeFailure>> Function()
  _getConfidentialSepaAvailability;
  final ExchangeAccessLifecycle? _access;
  final Preferences? _sessionPreferences;
  final ExchangeWebAuthEndpoints? _webAuthEndpoints;
  final ExchangeBasicAuthStore? _basicAuth;
  final ExchangeBasicAuthStore? _regtestBasicAuth;
  final ExchangeRecipients recipients;

  /// One financial write at a time per account, shared by every flow.
  final ExchangeWriteGate writeGate;

  const Exchange._(
    this._hasPendingOrders,
    this._getOrderStats,
    this._uploadKycDocument,
    this._getAccount,
    this._getUserSummary,
    this._listAnnouncements,
    this._saveUserPreference,
    this._defaultWallets,
    this._orders,
    this._chat,
    this._requestAccountDeletion,
    this._notifications,
    this.limitOrders,
    this.funding,
    this.virtualIbans,
    this._kyc,
    this._getConfidentialSepaAvailability,
    this._access,
    this.recipients,
    this._sessionPreferences,
    this._webAuthEndpoints,
    this._basicAuth,
    this._regtestBasicAuth,
    this.writeGate,
  );

  /// Opens the capability without doing I/O. [readSession] must return an
  /// authoritative snapshot of the current session; its epoch must change when
  /// the environment or access changes, even if the same key is later reused.
  /// The credential is never published by an Exchange operation.
  static Exchange open({
    required Uri mainnetEndpoint,
    required Uri testnetEndpoint,
    Uri? regtestEndpoint,
    required ExchangeSessionReader readSession,
    ExchangeNotificationBindings? notifications,
    Uri? paymentReturnUrl,
    Uri? regtestPaymentReturnUrl,
    ExchangeKycSetup? kyc,
    ExchangeAccessLifecycle? access,
    ExchangeCredentialStorage? credentialStorage,
    Preferences? sessionPreferences,
    ExchangeWebAuthEndpoints? webAuthEndpoints,
    ExchangeBasicAuthStore? basicAuth,
    ExchangeBasicAuthStore? regtestBasicAuth,
  }) => _open(
    mainnetEndpoint: mainnetEndpoint,
    testnetEndpoint: testnetEndpoint,
    regtestEndpoint: regtestEndpoint,
    readSession: readSession,
    notifications: notifications,
    paymentReturnUrl: paymentReturnUrl,
    regtestPaymentReturnUrl: regtestPaymentReturnUrl,
    kyc: kyc,
    access: access,
    credentialStorage: credentialStorage,
    sessionPreferences: sessionPreferences,
    webAuthEndpoints: webAuthEndpoints,
    basicAuth: basicAuth,
    regtestBasicAuth: regtestBasicAuth,
    openClient: (endpoint, readKey) => Bbx.open(
      endpoint: endpoint.toString(),
      readActiveApiKey: readKey,
      readAuthorization: _regtestLogin(endpoint, regtestBasicAuth),
      timeouts: BbxTimeouts.standard,
    ),
  );

  static Exchange _open({
    required Uri mainnetEndpoint,
    required Uri testnetEndpoint,
    Uri? regtestEndpoint,
    required ExchangeSessionReader readSession,
    required OpenInventoryClient openClient,
    ExchangeNotificationBindings? notifications,
    Uri? paymentReturnUrl,
    Uri? regtestPaymentReturnUrl,
    ExchangeKycSetup? kyc,
    ExchangeAccessLifecycle? access,
    ExchangeCredentialStorage? credentialStorage,
    Preferences? sessionPreferences,
    ExchangeWebAuthEndpoints? webAuthEndpoints,
    ExchangeBasicAuthStore? basicAuth,
    ExchangeBasicAuthStore? regtestBasicAuth,
  }) {
    final ExchangeOrderCacheStorage? orderCacheStorage =
        switch (credentialStorage) {
          final ExchangeStoreCarrier carrier => ExchangeOrderCacheStorage(
            carrier.exchangeStore,
          ),
          _ => null,
        };
    final orderCacheCoordinator = ExchangeOrderCacheCoordinator();
    final accessWatchSub = orderCacheStorage == null
        ? null
        : access?.watch().listen((state) {
            if (state.signedInSession == null) {
              orderCacheCoordinator.retainOnlySession(null);
            }
          });

    Future<Result<InventorySession, ExchangeFailure>> sessionSnapshot() async {
      switch (await readSession()) {
        case Err(:final failure):
          return Err(failure);
        case Ok(value: final session):
          final endpoint = switch (session.environment) {
            ExchangeEnvironment.mainnet => mainnetEndpoint,
            ExchangeEnvironment.testnet => testnetEndpoint,
            ExchangeEnvironment.regtest => regtestEndpoint,
          };
          if (endpoint == null) {
            return const Err(ExchangeUnsupportedNetworkFailure());
          }
          return Ok((
            endpoint: endpoint,
            environment: session.environment,
            epoch: session.epoch,
            apiKey: session.apiKey,
          ));
      }
    }

    CacheSessionKey? cacheSessionKeyOf(InventorySession s) {
      final key = s.apiKey;
      if (key == null || key.isEmpty) {
        orderCacheCoordinator.retainOnlySession(null);
        return null;
      }
      final sessionKey = (
        environment: s.environment,
        epoch: s.epoch,
        fingerprint: fingerprintOfApiKey(key),
      );
      orderCacheCoordinator.retainOnlySession(sessionKey);
      return sessionKey;
    }

    Future<Result<CacheSessionKey?, ExchangeFailure>> cacheSession() async =>
        (await sessionSnapshot()).map(cacheSessionKeyOf);

    bool matchesCacheSession(InventorySession s, CacheSessionKey expected) {
      final key = s.apiKey;
      return key != null &&
          key.isNotEmpty &&
          s.environment == expected.environment &&
          s.epoch == expected.epoch &&
          fingerprintOfApiKey(key) == expected.fingerprint;
    }

    Future<Result<T, ExchangeFailure>> withClientAndSession<T>(
      Future<Result<T, ExchangeFailure>> Function(Bbx, InventorySession)
      operation, {
      ExchangeEnvironment? environment,
      ExchangeSession? expectedSession,
      CacheSessionKey? expectedCacheSession,
      ExchangeFailure Function()? credentialReadFailure,
      _CompletionCheck completionCheck = _CompletionCheck.none,
    }) async {
      switch (await sessionSnapshot()) {
        case Err(failure: ExchangeCredentialReadFailure())
            when credentialReadFailure != null:
          return Err(credentialReadFailure());
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value)
            when environment != null && value.environment != environment:
          return const Err(ExchangeOperationStaleFailure());
        case Ok(:final value)
            when expectedSession != null &&
                (access?.session != expectedSession ||
                    value.environment != expectedSession.environment ||
                    value.epoch != expectedSession.epoch):
          return const Err(ExchangeOperationStaleFailure());
        case Ok(:final value)
            when expectedCacheSession != null &&
                !matchesCacheSession(value, expectedCacheSession):
          return const Err(ExchangeOperationStaleFailure());
        case Ok(:final value):
          var stale = false;
          Future<Result<String?, BbxCredentialUnavailableFailure>>
          readKey() async {
            if (await sessionSnapshot() case Ok(value: final current)
                when current == value &&
                    (expectedSession == null ||
                        access?.session == expectedSession) &&
                    (expectedCacheSession == null ||
                        matchesCacheSession(current, expectedCacheSession))) {
              return Ok(value.apiKey);
            }
            stale = true;
            return const Err(BbxCredentialUnavailableFailure());
          }
          final client = openClient(value.endpoint, readKey);
          try {
            final result = await operation(client, value);
            // A committed write remains successful even if the session
            // changes before its response arrives. An unknown recipient save
            // also belongs to the session that sent it: it may have committed,
            // so a session change must not turn it back into a retryable save.
            if (completionCheck == _CompletionCheck.write &&
                (result is Ok<T, ExchangeFailure> ||
                    (result is Err<T, ExchangeFailure> &&
                        result.failure
                            is RecipientsSaveOutcomeUnknownFailure))) {
              return result;
            }
            if (stale) return const Err(ExchangeOperationStaleFailure());
            if (completionCheck != _CompletionCheck.none) {
              switch (await sessionSnapshot()) {
                case Ok(value: final current) when current == value:
                  break;
                case _:
                  return const Err(ExchangeOperationStaleFailure());
              }
            }
            return result;
          } finally {
            // A 401 to a key of this session means the key is no longer
            // valid, whatever call got it: expire that session. The access
            // lifecycle ignores an epoch that has already ended.
            if (access != null && client.sessionRejected) {
              unawaited(
                ExpireExchangeSessionUsecase(
                  access,
                ).execute(epoch: value.epoch, environment: value.environment),
              );
            }
            client.dispose();
          }
      }
    }

    Future<Result<T, ExchangeFailure>> withClient<T>(
      Future<Result<T, ExchangeFailure>> Function(Bbx) operation, {
      ExchangeEnvironment? environment,
      ExchangeSession? expectedSession,
      CacheSessionKey? expectedCacheSession,
      ExchangeFailure Function()? credentialReadFailure,
      _CompletionCheck completionCheck = _CompletionCheck.none,
    }) => withClientAndSession<T>(
      (client, _) => operation(client),
      environment: environment,
      expectedSession: expectedSession,
      expectedCacheSession: expectedCacheSession,
      credentialReadFailure: credentialReadFailure,
      completionCheck: completionCheck,
    );

    Future<Result<void, ExchangeFailure>> sendChatMessage({
      required String text,
      List<SupportChatMessageAttachment>? attachments,
      ExchangeSession? expectedSession,
    }) => withClient(
      (client) => BbxApiSupportChatRepository(
        users: client.users,
        commcenter: client.commcenter,
      ).sendMessage(text: text, attachments: attachments),
      expectedSession: expectedSession,
      credentialReadFailure: ExchangeChatSendMessageFailure.new,
    );

    final inventory = PendingOrders(
      readSession: sessionSnapshot,
      openClient: openClient,
    );
    Future<Result<T, ExchangeFailure>> limitOrder<T>(
      ExchangeLimitOrderProblem problem,
      Future<Result<T, ExchangeFailure>> Function(BbxApiLimitOrderRepository)
      call,
    ) => withClientAndSession(
      (client, snapshot) => call(
        BbxApiLimitOrderRepository(
          client,
          cacheStorage: orderCacheStorage,
          coordinator: orderCacheCoordinator,
          session: cacheSessionKeyOf(snapshot),
          isCurrentSession: () async => switch (await sessionSnapshot()) {
            Ok(value: final current) => current == snapshot,
            Err() => false,
          },
        ),
      ),
      credentialReadFailure: () =>
          ExchangeLimitOrderFailure(problem, 'Exchange credential unavailable'),
    );

    final fundingReturnUrl =
        paymentReturnUrl ?? Uri.parse('https://app.bullbitcoin.com');
    BbxApiFundingRails fundingRails(
      Bbx client,
      ExchangeEnvironment environment,
    ) => BbxApiFundingRails(
      client,
      paymentReturnUrl: switch (environment) {
        ExchangeEnvironment.regtest =>
          regtestPaymentReturnUrl ?? fundingReturnUrl,
        ExchangeEnvironment.mainnet ||
        ExchangeEnvironment.testnet => fundingReturnUrl,
      },
    );
    Future<ExchangeRead<T>> fundRead<T>(
      ExchangeSession session,
      Future<ExchangeRead<T>> Function(BbxApiFundingRails) call,
    ) async => switch (await withClient<ExchangeRead<T>>(
      (client) async =>
          Ok(await call(fundingRails(client, session.environment))),
      environment: session.environment,
      completionCheck: _CompletionCheck.read,
    )) {
      Ok(:final value) => value,
      Err(:final failure) => readOfFailure<T>(failure),
    };
    ExchangeNotificationService? notificationService;
    bool closed = false;
    ExchangeNotificationService service() {
      if (closed) throw StateError('Exchange has closed');
      Future<Result<String?, Failure>> readKey(
        ExchangeEnvironment environment,
      ) async {
        if (notifications case final bindings?) {
          return bindings.readKey(environment: environment);
        }
        return (await readSession()).map(
          (session) =>
              session.environment == environment ? session.apiKey : null,
        );
      }

      // The epoch is read before each key read, so a refused handshake
      // expires only the session whose key it carried.
      BbxApiNotificationDatasource datasource(
        Uri endpoint,
        ExchangeEnvironment environment,
      ) {
        int? keyEpoch;
        return BbxApiNotificationDatasource(
          baseUrl: endpoint.toString(),
          readAuthorization: _regtestLogin(endpoint, regtestBasicAuth),
          readApiKey: () {
            keyEpoch = access?.session?.epoch;
            return readKey(environment);
          },
          onSessionRejected: () {
            final epoch = keyEpoch;
            if (access == null || epoch == null) return;
            unawaited(
              ExpireExchangeSessionUsecase(access)
                  .execute(epoch: epoch, environment: environment),
            );
          },
        );
      }

      return notificationService ??= ExchangeNotificationService(
        mainnetDatasource: datasource(
          mainnetEndpoint,
          ExchangeEnvironment.mainnet,
        ),
        testnetDatasource: datasource(
          testnetEndpoint,
          ExchangeEnvironment.testnet,
        ),
        regtestDatasource: regtestEndpoint == null
            ? null
            : datasource(regtestEndpoint, ExchangeEnvironment.regtest),
      );
    }

    return Exchange._(
      inventory.hasPendingOrders,
      () => withClient(
        (client) => BbxApiOrderStatsRepository(api: client).getOrderStats(),
      ),
      ({required fileBytes, required fileName}) => withClient(
        (client) => BbxApiKycRepository(api: client).uploadDocument(
          fileBytes: fileBytes,
          fileName: fileName,
          docType: 'ID',
          sourceDetail: 'SECURE_UPLOAD',
        ),
      ),
      (environment) => withClient(
        (client) => BbxApiAccountRepository(client).getAccount(),
        environment: environment,
        credentialReadFailure: ExchangeAccountUnavailableFailure.new,
      ),
      (environment) => withClient(
        (client) => BbxApiUserRepository(api: client).getUserSummary(),
        environment: environment,
      ),
      (environment) => withClient(
        (client) => BbxApiUserRepository(api: client).listAnnouncements(),
        environment: environment,
      ),
      (
        environment, {
        language,
        currency,
        dcaEnabled,
        autoBuyEnabled,
        emailNotificationsEnabled,
      }) => withClient(
        (client) => BbxApiUserRepository(api: client).saveUserPreference(
          language: language,
          currency: currency,
          dcaEnabled: dcaEnabled,
          autoBuyEnabled: autoBuyEnabled,
          emailNotificationsEnabled: emailNotificationsEnabled,
        ),
        environment: environment,
      ),
      (
        get: () => withClient(
          (client) =>
              BbxApiExchangeRecipientRepository(api: client)
                  .getDefaultWallets(),
          completionCheck: _CompletionCheck.read,
        ),
        save:
            ({
              required walletType,
              required address,
              existingRecipientId,
            }) async => switch (await withClient<ExchangeWrite<DefaultWallet>>(
              (client) async => Ok(
                await BbxApiExchangeRecipientRepository(api: client)
                    .saveDefaultWallet(
                      walletType: walletType,
                      address: address,
                      existingRecipientId: existingRecipientId,
                    ),
              ),
              completionCheck: _CompletionCheck.write,
            )) {
              Ok(:final value) => value,
              Err(:final failure) => writeNotRun(failure),
            },
        delete:
            ({
              required recipientId,
              required walletType,
              required address,
            }) async => switch (await withClient<ExchangeWrite<void>>(
              (client) async => Ok(
                await BbxApiExchangeRecipientRepository(api: client)
                    .deleteDefaultWallet(
                      recipientId: recipientId,
                      walletType: walletType,
                      address: address,
                    ),
              ),
              completionCheck: _CompletionCheck.write,
            )) {
              Ok(:final value) => value,
              Err(:final failure) => writeNotRun(failure),
            },
      ),
      (environment) => BbxApiOrderRepository(
        environment: environment,
        cacheStorage: orderCacheStorage,
        coordinator: orderCacheCoordinator,
        readSession: cacheSession,
        read: <T>(operation, {CacheSessionKey? expectedSession}) =>
            withClient<T>(
              (client) => operation(client),
              environment: environment,
              expectedCacheSession: expectedSession,
              completionCheck: _CompletionCheck.read,
            ),
        write: <T>(operation, {CacheSessionKey? expectedSession}) =>
            withClient<T>(
              (client) => operation(client),
              environment: environment,
              expectedCacheSession: expectedSession,
              completionCheck: _CompletionCheck.write,
            ),
      ),
      (
        getMessages: ({page, pageSize}) => withClient(
          (client) => BbxApiSupportChatRepository(
            users: client.users,
            commcenter: client.commcenter,
          ).getMessages(page: page, pageSize: pageSize),
          credentialReadFailure: ExchangeChatLoadMessagesFailure.new,
        ),
        sendMessage: sendChatMessage,
        getAttachment: (attachmentId) => withClient(
          (client) => BbxApiSupportChatRepository(
            users: client.users,
            commcenter: client.commcenter,
          ).getMessageAttachment(attachmentId),
          credentialReadFailure: ExchangeChatLoadAttachmentFailure.new,
        ),
        getUnreadCount: (session) async =>
            switch (await withClient<ExchangeRead<int>>(
              (client) async => Ok(
                await BbxApiSupportChatRepository(
                  users: client.users,
                  commcenter: client.commcenter,
                ).readUnreadMessageCount(),
              ),
              environment: session.environment,
              completionCheck: _CompletionCheck.read,
            )) {
              Ok(:final value) => value,
              Err(:final failure) => readNotRun(failure),
            },
        markAllRead: (session) async =>
            switch (await withClient<ExchangeWrite<void>>(
              (client) async => Ok(
                await BbxApiSupportChatRepository(
                  users: client.users,
                  commcenter: client.commcenter,
                ).markAllMessagesRead(),
              ),
              environment: session.environment,
            )) {
              Ok(:final value) => value,
              Err(:final failure) => writeNotRun(failure),
            },
      ),
      (session) => sendChatMessage(
        text: _accountDeletionMessage,
        expectedSession: session,
      ),
      (
        messages: () => service().messageStream,
        connect: (environment) => service().connect(environment),
        reconnect: (environment) => service().reconnect(environment),
        disconnect: () => notificationService?.disconnect(),
        close: () async {
          if (closed) return;
          closed = true;
          await accessWatchSub?.cancel();
          orderCacheCoordinator.retainOnlySession(null);
          await notificationService?.dispose();
        },
      ),
      ExchangeLimitOrdersImpl(
        listCached: () async {
          final sessionKey = switch (await cacheSession()) {
            Ok(:final value) => value,
            Err() => null,
          };
          if (sessionKey == null) return const Ok(<LimitOrder>[]);
          final cached = await BbxApiLimitOrderRepository.listActiveCached(
            storage: orderCacheStorage,
            coordinator: orderCacheCoordinator,
            session: sessionKey,
          );
          final afterKey = switch (await cacheSession()) {
            Ok(:final value) => value,
            Err() => null,
          };
          if (afterKey != sessionKey) return const Ok(<LimitOrder>[]);
          return cached;
        },
        listAuthorized: () => limitOrder(
          ExchangeLimitOrderProblem.load,
          (repository) => repository.listActiveAuthorized(),
        ),
        get: (id) => limitOrder(
          ExchangeLimitOrderProblem.load,
          (repository) => repository.get(id),
        ),
        create: (draft) async =>
            switch (await withClientAndSession<ExchangeWrite<LimitOrder>>(
              (client, snapshot) async => Ok(
                await BbxApiLimitOrderRepository(
                  client,
                  cacheStorage: orderCacheStorage,
                  coordinator: orderCacheCoordinator,
                  session: cacheSessionKeyOf(snapshot),
                ).create(draft),
              ),
              completionCheck: _CompletionCheck.write,
            )) {
              Ok(:final value) => value,
              Err(:final failure) => writeNotRun<LimitOrder>(failure),
            },
        findCreated: (draft) => limitOrder(
          ExchangeLimitOrderProblem.load,
          (repository) => repository.findCreatedLimitOrder(draft),
        ),
        cancel: (id) => limitOrder(
          ExchangeLimitOrderProblem.cancel,
          (repository) => repository.cancel(id),
        ),
        cancelAll: () => limitOrder(
          ExchangeLimitOrderProblem.cancel,
          (repository) => repository.cancelAll(),
        ),
        rate: (currency) => limitOrder(
          ExchangeLimitOrderProblem.load,
          (repository) => repository.getRate(currency),
        ),
        sellRate: (currency) => limitOrder(
          ExchangeLimitOrderProblem.load,
          (repository) => repository.getSellRate(currency),
        ),
      ),
      ExchangeFundingImpl(
        account: (session) => fundRead(session, (rails) => rails.account()),
        instructions: (session, request) =>
            fundRead(session, (rails) => rails.instructions(request)),
        institutions: (session, jurisdiction) =>
            fundRead(session, (rails) => rails.institutions(jurisdiction)),
        consent: (session) async =>
            switch (await withClient<ExchangeWrite<void>>(
              (client) async =>
                  Ok(await fundingRails(client, session.environment).consent()),
              environment: session.environment,
              completionCheck: _CompletionCheck.write,
            )) {
              Ok(:final value) => value,
              Err(:final failure) => writeNotRun<void>(failure),
            },
        consentOnAccount: (session) =>
            fundRead(session, (rails) => rails.consentOnAccount()),
      ),
      ExchangeVirtualIbansImpl(
        find: (environment) => withClient(
          (client) => BbxApiVirtualIbanRepository(client).find(),
          environment: environment,
        ),
        create: (environment) => withClient(
          (client) => BbxApiVirtualIbanRepository(client).create(),
          environment: environment,
        ),
      ),
      kyc == null
          ? null
          : ExchangeKycConfigurationRepository(
              kyc,
              () => _loadWebPreferences(
                sessionPreferences,
                basicAuth,
                regtestBasicAuth,
              ),
            ),
      () => withClient((client) async {
        switch (await BbxApiUserRepository(api: client).getUserSummary()) {
          case Err():
            return const Err(ExchangeAccountUnavailableFailure());
          case Ok(:final value):
            if (!value.isEligibleForConfidentialSepa) {
              return const Ok(ConfidentialSepaAvailability.unavailable);
            }
        }
        return (await BbxApiVirtualIbanRepository(client).find()).map(
          (iban) => iban is ActiveVirtualIban
              ? ConfidentialSepaAvailability.ready
              : ConfidentialSepaAvailability.needsVirtualIban,
        );
      }, completionCheck: _CompletionCheck.read),
      access,
      ExchangeRecipientsImpl(
        read: <T>(environment, operation) => withClient<T>(
          (client) => operation(client),
          environment: environment,
          completionCheck: _CompletionCheck.read,
        ),
        write: <T>(environment, operation) => withClient<T>(
          (client) => operation(client),
          environment: environment,
          completionCheck: _CompletionCheck.write,
        ),
      ),
      sessionPreferences,
      webAuthEndpoints,
      basicAuth,
      regtestBasicAuth,
      ExchangeWriteGate(),
    );
  }

  /// Applies onboarding's choice only if access has not already been set.
  @useResult
  Future<Result<void, ExchangeFailure>> applyInitialChoice(
    bool enabled,
  ) async =>
      await _access?.enable(onlyIfUnset: true, choice: enabled) ??
      const Err(ExchangeSessionClearFailure());

  ExchangeAccess get currentAccess =>
      _access?.current ?? const ExchangeAccessUnreadable();

  Stream<ExchangeAccess> watchAccess() =>
      _access?.watch() ?? Stream.value(currentAccess);

  /// Whether a signed-in user can trade on the current platform and network.
  Stream<bool> watchTradingVisibility({
    required ExchangePlatform platform,
    required Stream<bool> superuserChanges,
  }) => observeExchangeTradingVisibility(
    platform: platform,
    superuserChanges: superuserChanges,
    preferences: _sessionPreferences,
    currentAccess: () => currentAccess,
    watchAccess: watchAccess,
    networkUnavailable: networkUnavailable,
  );

  /// Whether the Exchange shortcut can appear on Wallet Home.
  Stream<bool> watchWalletShortcutVisibility({
    required ExchangePlatform platform,
    required bool Function() currentSuperuser,
    required Stream<bool> superuserChanges,
  }) => observeExchangeWalletShortcut(
    platform: platform,
    currentSuperuser: currentSuperuser,
    superuserChanges: superuserChanges,
    currentAccess: () => currentAccess,
    watchAccess: watchAccess,
    networkUnavailable: networkUnavailable,
  );

  @useResult
  Future<Result<ExchangeWebPreferences, ExchangeFailure>>
  loadWebPreferences() =>
      _loadWebPreferences(_sessionPreferences, _basicAuth, _regtestBasicAuth);

  static Future<Result<ExchangeWebPreferences, ExchangeFailure>>
  _loadWebPreferences(
    ActiveEnvironmentReader? environment,
    ExchangeBasicAuthStore? basicAuth,
    ExchangeBasicAuthStore? regtestBasicAuth,
  ) async {
    if (environment == null || basicAuth == null) {
      return const Err(ExchangeUnexpectedFailure());
    }
    return GetExchangeWebSettingsUsecase(
      environment: environment,
      basicAuth: basicAuth,
      regtestBasicAuth: regtestBasicAuth,
    ).execute();
  }

  /// Reads the regtest login for [endpoint], or null when [endpoint] is not one
  /// of the servers it belongs to. An unreadable login is sent as none, which
  /// those servers refuse.
  static Future<String?> Function()? _regtestLogin(
    Uri endpoint,
    ExchangeBasicAuthStore? store,
  ) => store == null || !RegtestProfile.isBehindLogin(endpoint)
      ? null
      : () async => (await store.read()).fold(
          (values) => values.authorizationHeader,
          (_) => null,
        );

  /// The sandbox's Basic Auth as stored. A failed read is not an empty value.
  @useResult
  Future<Result<ExchangeBasicAuthValues, ExchangeFailure>>
  readTestnetBasicAuth() async =>
      await _basicAuth?.read() ?? const Err(ExchangeCredentialReadFailure());

  /// Replaces the sandbox's Basic Auth; a null field clears it.
  @useResult
  Future<Result<void, ExchangeFailure>> saveTestnetBasicAuth({
    String? username,
    String? password,
  }) async =>
      await _basicAuth?.save(username: username, password: password) ??
      const Err(ExchangeBasicAuthSaveFailure());

  /// The Basic Auth of Bull Bitcoin's regtest servers.
  @useResult
  Future<Result<ExchangeBasicAuthValues, ExchangeFailure>>
  readRegtestBasicAuth() async =>
      await _regtestBasicAuth?.read() ??
      const Err(ExchangeCredentialReadFailure());

  /// Replaces the regtest Basic Auth; a null field clears it.
  @useResult
  Future<Result<void, ExchangeFailure>> saveRegtestBasicAuth({
    String? username,
    String? password,
  }) async =>
      await _regtestBasicAuth?.save(username: username, password: password) ??
      const Err(ExchangeBasicAuthSaveFailure());

  /// Whether the active network has no Exchange service.
  Future<bool> networkUnavailable() async =>
      switch (await loadWebPreferences()) {
        Err(failure: ExchangeUnsupportedNetworkFailure()) => true,
        _ => false,
      };

  /// Decides whether a trading route may open now.
  @useResult
  Future<Result<ExchangeAvailability, ExchangeFailure>>
  guardTradingEntry() async =>
      await _access?.tradingAvailability() ??
      const Err(ExchangeAccountUnavailableFailure());

  @useResult
  Future<Result<void, ExchangeFailure>> resolveAccess() async =>
      await _access?.resolve() ?? const Err(ExchangeSessionClearFailure());

  @useResult
  Future<Result<void, ExchangeFailure>> enableAccess({
    bool forSupport = false,
  }) async =>
      await _access?.enable(forSupport: forSupport) ??
      const Err(ExchangeSessionClearFailure());

  /// Completes one WebView authentication. The session owner checks the
  /// active environment and the view lifetime before saving a credential.
  @useResult
  Future<Result<void, ExchangeFailure>> authenticateWebSession({
    required ExchangeEnvironment environment,
    required bool Function() isCurrent,
    required Future<Object> Function(String) evaluateJavaScript,
  }) async {
    final access = _access;
    final endpoints = _webAuthEndpoints;
    if (access == null || endpoints == null) {
      return const Err(ExchangeAuthenticationFailure());
    }
    final signInUrl = switch (environment) {
      ExchangeEnvironment.mainnet => endpoints.mainnet,
      ExchangeEnvironment.testnet => endpoints.testnet,
      ExchangeEnvironment.regtest => endpoints.regtest,
    };
    if (signInUrl == null) {
      return const Err(ExchangeUnsupportedNetworkFailure());
    }
    return CompleteExchangeAuthenticationUsecase(
      authRepository: ExchangeAuthRepositoryImpl(
        datasource: ExchangeWebAuthDatasource(
          signInUrl: signInUrl,
          evaluateJavaScript: evaluateJavaScript,
          isOpen: isCurrent,
        ),
      ),
      access: access,
      environment: environment,
    ).execute(isCurrent: isCurrent);
  }

  /// Loads the account of [session]; see [GetExchangeAccountUsecase].
  @useResult
  Future<Result<UserSummary, ExchangeFailure>> loadAccount(
    ExchangeSession session,
  ) async {
    final access = _access;
    if (access == null) return const Err(ExchangeAccountUnavailableFailure());
    return GetExchangeAccountUsecase(
      exchange: this,
      access: access,
      expire: ExpireExchangeSessionUsecase(access),
    ).execute(session);
  }

  @useResult
  Future<Result<List<Announcement>, ExchangeFailure>> loadAnnouncements(
    ExchangeSession session,
  ) async {
    final access = _access;
    if (access == null) {
      return const Err(ExchangeAnnouncementsUnavailableFailure());
    }
    return GetExchangeAnnouncementsUsecase(
      exchange: this,
      access: access,
    ).execute(session);
  }

  /// The current session, when signed in.
  ExchangeSession? get currentSession => _access?.session;

  /// Changes the fields of [patch] that differ from the account of
  /// [session]; see [UpdateExchangePreferences]. This is the only way the
  /// app writes account preferences.
  @useResult
  Future<Result<void, ExchangeFailure>> updatePreferences(
    ExchangeSession session,
    ExchangePreferencesPatch patch,
  ) => UpdateExchangePreferences(
    readSummary: getUserSummary,
    write: saveUserPreference,
    currentSession: () => _access?.session,
  ).execute(session, patch);

  /// [updatePreferences] for the session signed in now.
  @useResult
  Future<Result<void, ExchangeFailure>> updateCurrentPreferences(
    ExchangePreferencesPatch patch,
  ) async => switch (_access?.session) {
    null => const Err(ExchangeNotAuthenticatedFailure()),
    final session => updatePreferences(session, patch),
  };

  WatchExchangeNotificationsUsecase? get _currentNotifications {
    final access = _access;
    final preferences = _sessionPreferences;
    return access == null || preferences == null
        ? null
        : WatchExchangeNotificationsUsecase(exchange: this);
  }

  Stream<NotificationMessage> watchAccountChanges() =>
      _currentNotifications?.accountChanges() ?? const Stream.empty();

  /// Emits whenever the server says the support chat has a new message.
  Stream<NotificationMessage> watchSupportMessages() =>
      _currentNotifications?.supportMessages() ?? const Stream.empty();

  /// Reopens the current session's socket after the app comes back; the
  /// platform may have dropped it while hidden. Nothing while signed out:
  /// the socket belongs to the signed-in state.
  Future<void> reconnectCurrentNotifications() async {
    await _access?.reconnectNotifications();
  }

  @useResult
  Future<Result<void, ExchangeFailure>> signOut() async =>
      await _access?.signOut() ?? const Err(ExchangeSessionClearFailure());

  /// Clears the local session and disables Exchange on this device.
  @useResult
  Future<Result<void, ExchangeFailure>> disableAccess() async =>
      await _access?.disableAccess() ??
      const Err(ExchangeSessionClearFailure());

  static const _accountDeletionMessage = 'I want to delete my account';

  /// Requests deletion only for the session the user confirmed. A request
  /// already sent for that session must not disable a replacement session.
  @useResult
  Future<Result<ExchangeAccountDeletionOutcome, ExchangeFailure>>
  deleteAccount({required ExchangeSession expectedSession}) async {
    final access = _access;
    if (access == null) {
      return const Err(ExchangeNotAuthenticatedFailure());
    }
    final session = access.session;
    if (session == null) {
      return const Err(ExchangeNotAuthenticatedFailure());
    }
    if (session != expectedSession) {
      return const Ok(ExchangeAccountDeletionOutcome.stale);
    }
    final result = await _requestAccountDeletion(session);
    if (access.session != session) {
      return const Ok(ExchangeAccountDeletionOutcome.stale);
    }
    if (result case Err(failure: ExchangeOperationStaleFailure())) {
      return const Ok(ExchangeAccountDeletionOutcome.stale);
    }
    if (result case Err(:final failure)) {
      return Err(switch (failure) {
        ExchangeUnsupportedNetworkFailure() => failure,
        _ => ExchangeAccountDeletionRequestFailure(
          'sendSupportChatMessage failed: ${failure.runtimeType}',
        ),
      });
    }
    return (await access.disableAccess()).map(
      (_) => ExchangeAccountDeletionOutcome.completed,
    );
  }

  /// Returns false only after scanning a complete, stable session inventory.
  /// A signed-out account cannot establish absence.
  @useResult
  Future<Result<bool, ExchangeFailure>> hasPendingOrders() =>
      _hasPendingOrders();

  @useResult
  Future<Result<OrderStatistics, ExchangeFailure>> getOrderStats() =>
      _getOrderStats();

  @useResult
  Future<Result<ExchangeKycConfiguration, ExchangeFailure>> loadKyc() async =>
      await _kyc?.load() ?? const Err(ExchangeUnexpectedFailure());

  @useResult
  Future<Result<void, ExchangeFailure>> uploadKycDocument({
    required List<int> fileBytes,
    required String fileName,
  }) => _uploadKycDocument(fileBytes: fileBytes, fileName: fileName);

  /// Reads the account, distinguishing an HTTP 401 from an absent local key.
  @useResult
  Future<Result<UserSummary, ExchangeFailure>> getAccount(
    ExchangeEnvironment environment,
  ) => _getAccount(environment);

  /// Reads the summary with the historical account-availability semantics.
  @useResult
  Future<Result<UserSummary, ExchangeFailure>> getUserSummary([
    ExchangeEnvironment? environment,
  ]) => _getUserSummary(environment);

  /// Checks account eligibility and then the IBAN under one session. A failed
  /// lookup is distinct from an eligible account without an active IBAN.
  @useResult
  Future<Result<ConfidentialSepaAvailability, ExchangeFailure>>
  getConfidentialSepaAvailability() => _getConfidentialSepaAvailability();

  @useResult
  Future<Result<List<Announcement>, ExchangeFailure>> listAnnouncements(
    ExchangeEnvironment environment,
  ) => _listAnnouncements(environment);

  /// Replaces the account's preference set: the wire call under
  /// [updatePreferences], which is what callers use.
  @useResult
  Future<Result<void, ExchangeFailure>> saveUserPreference(
    ExchangeEnvironment environment, {
    String? language,
    String? currency,
    bool? dcaEnabled,
    String? autoBuyEnabled,
    bool? emailNotificationsEnabled,
  }) => _saveUserPreference(
    environment,
    language: language,
    currency: currency,
    dcaEnabled: dcaEnabled,
    autoBuyEnabled: autoBuyEnabled,
    emailNotificationsEnabled: emailNotificationsEnabled,
  );

  /// Binds operations to the caller's selected backend, not to a credential.
  /// Every request checks that the active session still matches that backend.
  ExchangeOrders orders(ExchangeEnvironment environment) =>
      _orders(environment);

  @useResult
  Future<Result<DefaultWallets, ExchangeFailure>> getDefaultWallets() =>
      _defaultWallets.get();

  /// [WriteOutcomeUnknown] means the default wallet may be saved: re-read the
  /// default wallets before saving again.
  @useResult
  Future<ExchangeWrite<DefaultWallet>> saveDefaultWallet({
    required BtcNetwork walletType,
    required String address,
    String? existingRecipientId,
  }) => _defaultWallets.save(
    walletType: walletType,
    address: address,
    existingRecipientId: existingRecipientId,
  );

  /// [WriteOutcomeUnknown] means the default flag may be unset: re-read the
  /// default wallets before unsetting again.
  @useResult
  Future<ExchangeWrite<void>> deleteDefaultWallet({
    required String recipientId,
    required BtcNetwork walletType,
    required String address,
  }) => _defaultWallets.delete(
    recipientId: recipientId,
    walletType: walletType,
    address: address,
  );

  /// The default wallets of [session]'s account. A read for a session that
  /// is no longer the current one is never sent
  /// ([ExchangeSessionRejection.sessionChanged]).
  @useResult
  Future<ExchangeRead<DefaultWallets>> readDefaultWallets(
    ExchangeSession session,
  ) async {
    if (_access?.session != session) {
      return const ReadSessionRejected(ExchangeSessionRejection.sessionChanged);
    }
    return switch (await _defaultWallets.get()) {
      Ok(:final value) => ReadGot(value),
      Err(:final failure) => readNotRun(failure),
    };
  }

  /// Saves a default wallet of [session]'s account through [writeGate]
  /// ([FinancialWriteKind.defaultWalletSave]), so it never runs next to
  /// another financial write of that account.
  @useResult
  Future<GatedWrite<ExchangeWrite<DefaultWallet>>> saveSessionDefaultWallet(
    ExchangeSession session, {
    required BtcNetwork walletType,
    required String address,
    String? existingRecipientId,
  }) => writeGate.run(
    session,
    FinancialWriteKind.defaultWalletSave,
    () async => _access?.session != session
        ? const WriteNotSent(ExchangeNotSentReason.sessionChanged)
        : await saveDefaultWallet(
            walletType: walletType,
            address: address,
            existingRecipientId: existingRecipientId,
          ),
  );

  /// Unsets a default wallet of [session]'s account through [writeGate]
  /// ([FinancialWriteKind.defaultWalletUnset]).
  @useResult
  Future<GatedWrite<ExchangeWrite<void>>> unsetSessionDefaultWallet(
    ExchangeSession session, {
    required String recipientId,
    required BtcNetwork walletType,
    required String address,
  }) => writeGate.run(
    session,
    FinancialWriteKind.defaultWalletUnset,
    () async => _access?.session != session
        ? const WriteNotSent(ExchangeNotSentReason.sessionChanged)
        : await deleteDefaultWallet(
            recipientId: recipientId,
            walletType: walletType,
            address: address,
          ),
  );

  @useResult
  Future<Result<List<SupportChatMessage>, ExchangeFailure>> getSupportMessages({
    int? page,
    int? pageSize,
  }) => _chat.getMessages(page: page, pageSize: pageSize);

  @useResult
  Future<Result<void, ExchangeFailure>> sendSupportMessage({
    required String text,
    List<SupportChatMessageAttachment>? attachments,
  }) => _chat.sendMessage(text: text, attachments: attachments);

  @useResult
  Future<Result<SupportChatMessageAttachment, ExchangeFailure>>
  getSupportAttachment(String attachmentId) =>
      _chat.getAttachment(attachmentId);

  /// How many support messages [session]'s user has not read. A read for a
  /// session that is no longer the current one is never sent.
  @useResult
  Future<ExchangeRead<int>> readUnreadSupportCount(
    ExchangeSession session,
  ) async => _access?.session != session
      ? const ReadSessionRejected(ExchangeSessionRejection.sessionChanged)
      : await _chat.getUnreadCount(session);

  /// Marks every support message of [session]'s user as read; never sent
  /// for a session that is no longer the current one.
  @useResult
  Future<ExchangeWrite<void>> markSupportMessagesRead(
    ExchangeSession session,
  ) async => _access?.session != session
      ? const WriteNotSent(ExchangeNotSentReason.sessionChanged)
      : await _chat.markAllRead(session);

  /// Broadcasts messages and recoverable failures from the active socket.
  /// An [Err] does not close the stream. Failures before opening a socket
  /// (such as an unavailable environment) are returned by the command only.
  Stream<Result<NotificationMessage, ExchangeFailure>> get notifications =>
      _notifications.messages();

  /// Opens the socket of [environment]. The access lifecycle calls it when
  /// a session of that environment starts.
  @useResult
  Future<Result<void, ExchangeFailure>> connectNotifications(
    ExchangeEnvironment environment,
  ) => _notifications.connect(environment);

  @useResult
  Future<Result<void, ExchangeFailure>> reconnectNotifications(
    ExchangeEnvironment environment,
  ) => _notifications.reconnect(environment);

  void disconnectNotifications() => _notifications.disconnect();

  Future<void> close() => _notifications.close();
}

/// Builds the public capability with scenario-controlled results.
Exchange exchangeForTesting({
  Future<Result<bool, ExchangeFailure>> Function()? hasPendingOrders,
  Future<Result<OrderStatistics, ExchangeFailure>> Function()? getOrderStats,
  Future<Result<void, ExchangeFailure>> Function({
    required List<int> fileBytes,
    required String fileName,
  })?
  uploadKycDocument,
  Future<Result<UserSummary, ExchangeFailure>> Function(ExchangeEnvironment)?
  getAccount,
  Future<Result<UserSummary, ExchangeFailure>> Function(ExchangeEnvironment?)?
  getUserSummary,
  Future<Result<List<Announcement>, ExchangeFailure>> Function(
    ExchangeEnvironment,
  )?
  listAnnouncements,
  Future<Result<void, ExchangeFailure>> Function(
    ExchangeEnvironment, {
    String? language,
    String? currency,
    bool? dcaEnabled,
    String? autoBuyEnabled,
    bool? emailNotificationsEnabled,
  })?
  saveUserPreference,
  Future<Result<DefaultWallets, ExchangeFailure>> Function()? getDefaultWallets,
  Future<ExchangeWrite<DefaultWallet>> Function({
    required BtcNetwork walletType,
    required String address,
    String? existingRecipientId,
  })?
  saveDefaultWallet,
  Future<ExchangeWrite<void>> Function({
    required String recipientId,
    required BtcNetwork walletType,
    required String address,
  })?
  deleteDefaultWallet,
  ExchangeOrders Function(ExchangeEnvironment)? orders,
  ExchangeChatOperations? chat,
  ExchangeNotificationOperations? notifications,
  ExchangeLimitOrders? limitOrders,
  ExchangeFunding? funding,
  ExchangeVirtualIbans? virtualIbans,
  Future<Result<ConfidentialSepaAvailability, ExchangeFailure>> Function()?
  getConfidentialSepaAvailability,
  ExchangeRecipients? recipients,
  ExchangeAccessLifecycle? access,
  Preferences? sessionPreferences,
  ExchangeBasicAuthStore? basicAuth,
  ExchangeBasicAuthStore? regtestBasicAuth,
  ExchangeWriteGate? writeGate,
}) => Exchange._(
  hasPendingOrders ?? () => throw StateError('Unexpected inventory request'),
  getOrderStats ?? () => throw StateError('Unexpected statistics request'),
  uploadKycDocument ??
      ({required fileBytes, required fileName}) =>
          throw StateError('Unexpected document upload'),
  getAccount ?? (_) => throw StateError('Unexpected account request'),
  getUserSummary ?? (_) => throw StateError('Unexpected user summary request'),
  listAnnouncements ??
      (_) => throw StateError('Unexpected announcements request'),
  saveUserPreference ??
      (
        _, {
        language,
        currency,
        dcaEnabled,
        autoBuyEnabled,
        emailNotificationsEnabled,
      }) => throw StateError('Unexpected preference write'),
  (
    get:
        getDefaultWallets ??
        () => throw StateError('Unexpected default wallet read'),
    save:
        saveDefaultWallet ??
        ({required walletType, required address, existingRecipientId}) =>
            throw StateError('Unexpected default wallet write'),
    delete:
        deleteDefaultWallet ??
        ({required recipientId, required walletType, required address}) =>
            throw StateError('Unexpected default wallet removal'),
  ),
  orders ?? (_) => throw StateError('Unexpected order request'),
  chat ??
      (
        getMessages: ({page, pageSize}) =>
            throw StateError('Unexpected chat history request'),
        sendMessage: ({required text, attachments}) =>
            throw StateError('Unexpected chat send'),
        getAttachment: (_) =>
            throw StateError('Unexpected chat attachment request'),
        getUnreadCount: (_) =>
            throw StateError('Unexpected chat unread count request'),
        markAllRead: (_) => throw StateError('Unexpected chat mark read'),
      ),
  (_) =>
      chat?.sendMessage(text: Exchange._accountDeletionMessage) ??
      (throw StateError('Unexpected account deletion')),
  notifications ??
      (
        messages: () => const Stream.empty(),
        connect: (_) => throw StateError('Unexpected notification connect'),
        reconnect: (_) => throw StateError('Unexpected notification reconnect'),
        disconnect: () {},
        close: () async {},
      ),
  limitOrders ??
      ExchangeLimitOrdersImpl(
        listCached: () => throw StateError('Unexpected cached limit orders'),
        listAuthorized: () =>
            throw StateError('Unexpected authorized limit orders'),
        get: (_) => throw StateError('Unexpected limit order read'),
        create: (_) => throw StateError('Unexpected limit order create'),
        findCreated: (_) => throw StateError('Unexpected limit order recovery'),
        cancel: (_) => throw StateError('Unexpected limit order cancel'),
        cancelAll: () => throw StateError('Unexpected limit order bulk cancel'),
        rate: (_) => throw StateError('Unexpected limit order rate'),
        sellRate: (_) => throw StateError('Unexpected sell rate'),
      ),
  funding ??
      ExchangeFundingImpl(
        account: (_) => throw StateError('Unexpected funding account read'),
        instructions: (_, _) =>
            throw StateError('Unexpected funding instructions request'),
        institutions: (_, _) =>
            throw StateError('Unexpected funding institution lookup'),
        consent: (_) => throw StateError('Unexpected funding consent'),
        consentOnAccount: (_) =>
            throw StateError('Unexpected funding consent re-read'),
      ),
  virtualIbans ??
      ExchangeVirtualIbansImpl(
        find: (_) => throw StateError('Unexpected virtual IBAN lookup'),
        create: (_) => throw StateError('Unexpected virtual IBAN creation'),
      ),
  null,
  getConfidentialSepaAvailability ??
      () => throw StateError('Unexpected Confidential SEPA availability check'),
  access,
  recipients ??
      ExchangeRecipientsImpl(
        read: <T>(_, _) => throw StateError('Unexpected fiat recipient read'),
        write: <T>(_, _) => throw StateError('Unexpected fiat recipient write'),
      ),
  sessionPreferences,
  null,
  basicAuth,
  regtestBasicAuth,
  writeGate ?? ExchangeWriteGate(),
);

Exchange exchangeWithTransportForTesting({
  required ExchangeSessionReader readSession,
  required OpenInventoryClient openClient,
  ExchangeAccessLifecycle? access,
}) => Exchange._open(
  mainnetEndpoint: Uri.parse('https://mainnet.example.invalid'),
  testnetEndpoint: Uri.parse('https://testnet.example.invalid'),
  regtestEndpoint: Uri.parse('https://regtest.example.invalid'),
  regtestPaymentReturnUrl: Uri.parse('https://app-regtest.example.invalid'),
  readSession: readSession,
  openClient: openClient,
  access: access,
);
