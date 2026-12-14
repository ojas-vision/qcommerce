# Ojas API container. Render builds this on its free plan (Render has no native .NET runtime, so Docker it is).
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY src/Ojas.Api/Ojas.Api.csproj src/Ojas.Api/
RUN dotnet restore src/Ojas.Api/Ojas.Api.csproj
COPY src/ src/
RUN dotnet publish src/Ojas.Api/Ojas.Api.csproj -c Release -o /app --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=build /app .
ENV ASPNETCORE_ENVIRONMENT=Production \
    DOTNET_gcServer=0
# Render injects PORT (10000 by default); Program.cs listens on it.
EXPOSE 10000
USER $APP_UID
ENTRYPOINT ["dotnet", "Ojas.Api.dll"]
