import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Parsed universal deep-link coordinates for `/b/:bookId/v/:vol/p/:page`.
class BookRouteParams {
  const BookRouteParams({
    required this.bookId,
    required this.volume,
    required this.page,
  });

  final String bookId;
  final int volume;
  final int page;

  String toLocation() => '/b/$bookId/v/$volume/p/$page';

  static BookRouteParams fromPathParameters(Map<String, String> params) {
    final bookId = params['bookId'] ?? '';
    final vol = int.tryParse(params['vol'] ?? '') ?? 1;
    final page = int.tryParse(params['page'] ?? '') ?? 1;
    return BookRouteParams(
      bookId: bookId,
      volume: vol < 1 ? 1 : vol,
      page: page < 1 ? 1 : page,
    );
  }
}

/// Builds the declarative `GoRouter` supporting `/b/:bookId/v/:vol/p/:page`.
GoRouter createAppRouter({
  required Widget Function(BuildContext context, int initialTab) shellBuilder,
  required Widget Function(BuildContext context, BookRouteParams params)
      readerBuilder,
  String initialLocation = '/',
}) {
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => shellBuilder(context, 0),
      ),
      GoRoute(
        path: '/search',
        builder: (context, _) => shellBuilder(context, 1),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, _) => shellBuilder(context, 3),
      ),
      GoRoute(
        path: '/b/:bookId/v/:vol/p/:page',
        builder: (context, state) => readerBuilder(
          context,
          BookRouteParams.fromPathParameters(state.pathParameters),
        ),
      ),
    ],
  );
}
